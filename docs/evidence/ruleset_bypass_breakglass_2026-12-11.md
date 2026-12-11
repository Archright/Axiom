# Ruleset break-glass record - PR #1191 (2026-12-11)

## Scope

PR #1191 lands the bounded Kani/CBMC C3 refutation backend for
`SPEC-SERDE-ISF64-AP`. It touches the trust surface
(`.github/workflows/axiom-operational-slice.yml`, `config/policy/epoch_manifest.json`,
`config/trusted_writer_set.json`), so the independent `admission-check`
intentionally rejected the PR-head venue. The landing used the audited MUST-T2
break-glass lane.

## Approval

| Field | Value |
|---|---|
| Operator | `wintrover` (sole `@Archright/architect` member) |
| Approval | affirmative point-in-time approval in the operator session |
| Approval text | "Delegate merge to agent (Recommended)" (in-session question response) |
| Approval scope | per-PR delegation for #1191 plus break-glass ruleset window |
| Approval record | in-session response recorded in the PR #1191 body; no external issue comment is claimed |
| Recorded before merge | yes, at window open `2026-12-11T09:04:47.0749568Z` |
| Executor | agent under explicit per-PR delegation from `wintrover` |

## Landing

| Field | Value |
|---|---|
| Main commit before landing | `c8c5f544bf1e46237caf884416dc2b537a4bef71` |
| PR head | `62289317b074dca0703e7931f1bad934271bc7d9` |
| Merge commit | `9d31ea48a399a711fae441f550076278369ce3f4` |
| Merged at | `2026-12-11T09:04:52Z` |
| Merge lane | `gh pr merge 1191 --merge --admin --match-head-commit 62289317...` after temporary ruleset bypass |

No queue entry was created for #1191; the landing used the direct admin lane.
The first-parent merge base is `c8c5f544...`; the PR's declared base
`320d6f62...` was stale, and GitHub reported `mergeable=MERGEABLE` before the
merge. The canonical main run is the post-merge authority.

## Pre-merge observation

On PR head `62289317...`, all required contexts except the App
`admission-check` were green:

- `bsec-integrity`
- `generation-acceptance`
- `axiom-operational-slice` (including the `kani-c3-refutation` and
  `static-gates` jobs)
- `publication-integrity`
- `readiness-verdict` (with `readiness-payload` success)
- `verify-trusted-writer-set`

The App `admission-check` was red by design:

```text
trust_surface=FAIL
touched=27 manifest_touched=4
reasons=mismatch:.github/workflows/admission-check.yml,
        mismatch:.github/workflows/axiom-operational-slice.yml,
        mismatch:config/policy/epoch_manifest.json,
        tws_protected_field:pathSetDigest,
        tws_protected_field:trustedAdmissionWorkflowSha
auto_admitted=false
```

The `kani-c3-refutation` job passed: C3 prove `KANI_C3=FAIL`, witness
`KANI_CONTROL=SUCCESS`, witness report `INCONCLUSIVE`, evidence gate `PASS`,
and the witness did not overwrite the C3 state/evidence.

## Ruleset window

Both landing rulesets were snapshotted before mutation and restored
immediately after the merge. The raw snapshot SHA-256 is over the UTF-8 `GET`
body at snapshot time; the normalized projection is
`{name,target,enforcement,conditions,rules,bypass_actors}` serialized as
compact UTF-8 JSON and hashed with SHA-256.

| Ruleset | Pre-change raw snapshot sha256 | Pre-change normalized projection sha256 | Restore `updated_at` | Final bypass |
|---|---|---|---|---|
| `27097366` (`main`) | `41c23dfa2a3ff819c8dab1553d7ebdd6dd8a61fe2d20eb81890fc0473a40e7d5` | `8b43c508a1042ed9c72f11e2a9fdeabf2c2bd65fe3e3b92219426d20dd3da979` | `2026-12-11T18:04:54.400+09:00` | `[]` |
| `27525972` (`main-admission`) | `e88a86659f7ea38f568d6ffb61e0bfdd34f35203d0c846a4408611c70b17f252` | `a620c70118242b6b28c0d1b60c69650c8223e68cc09430e07a7752ea72766fbe` | `2026-12-11T18:04:55.142+09:00` | `[]` |

Temporary bypass:
`{actor_id: null, actor_type: "OrganizationAdmin", bypass_mode: "pull_request"}`
on both rulesets. Apply readback: `bypass_actors` length `1` on both.
Final readback: both `enforcement=active`, `bypass_actors=[]`,
`current_user_can_bypass=never`, and the normalized projections match the
pre-change snapshots exactly (`True` for both).

Window: open `2026-12-11T09:04:47.0749568Z`, close
`2026-12-11T09:04:56.5521498Z`; elapsed `9.477s`.

## Post-merge canonical evidence

Canonical main runs on merge commit `9d31ea48...`:

| Run | Workflow | Result |
|---|---|---|
| `48750688154` | `axiom-operational-slice` | success: `kani-c3-refutation`, `static-gates`, `axiom-operational-slice`, `readiness-payload`, `readiness-verdict` |
| `48750688602` | `fresh-prove-observation` | success |
| `48750688144` | `trusted-writer-set` | success |
| `48750685995` | CodeQL | success |

Downloaded artifact `kani-c3-refutation-evidence` from run `48750688154`
validated with the committed `bin/kani_c3_evidence_gate` after replacing only
the runner-local path prefix with a local replay root:

```text
KANI_C3_EVIDENCE_GATE: PASS
verdict=FAIL gateVerdict=FAIL verificationComplete=false
required=1 unsatisfied=1 attempted=1 proofFailed=1 anomalies=0
subject=serde_json 1.0.154
bundle=32e2b484d73ede0bbf64a2cf0879c4259422497d8aec4ee67d448de9ae7843d3
raw c3-schema.json sha256=5f084c7eb46512ec8f8eb9a30db672d2aff75d938e08f5ff026674cf5947edfe
```

Original artifact hashes (before local path rewrite):

- `logs/ax_proof_state.json`: `a2409757af2ea37cf6d2785e21ab6618e6703b222efeb38355e69fedf959da88`
- `logs/kani-c3/evidence.json`: `8d92ebd0c0d02fc716c74564c9015c862b0d44bbfaaa78b106edc4773e00b85d`
- `logs/kani-c3/c3-schema.json`: `5f084c7eb46512ec8f8eb9a30db672d2aff75d938e08f5ff026674cf5947edfe`
- `logs/kani-c3/kani-output.log`: `0e3e655777a52934c8aeba568b251e741f1ddb10e3bf260481772bf1eb4761e9`

The witness artifact records `harnesses::c3_witness_2p64`
`KANI_CONTROL=SUCCESS` and `INCONCLUSIVE control preserved; C3 state/evidence
unchanged`.

## Local verification

- `bin/axiom-gate commit` on `62289317` passed, including `make test`
  (perf budget) and spec drift.
- `make build` passed; `make check-nim-theater` passed.
- `bin/kani_c3_evidence_gate` passed against the uploaded PR artifact and the
  uploaded canonical main artifact with the canonical LF hash constants.
- Local Kani re-execution after the EOL canonicalization change is blocked
  because this WSL host has no `rustup`; the CI `kani-c3-refutation` job is the
  final execution evidence. The earlier local C3 acceptance (before
  canonicalization) remains in
  `docs/evidence/kani_c3_local_acceptance_2026-12-11.md`.

## Trust anchors and residuals

This break-glass edited no policy, workflow, closure, epoch, or ruleset field
beyond the temporary `bypass_actors` entry. The epoch rotation and workflow
changes are part of the landed PR #1191 content, not of this record.

Residuals unchanged: the agent credential still has ruleset `PUT` capability
(issue #360); no readiness GO, `R1.json`, or trust-boundary row is claimed; no
general Rust readiness claim; the host toolchain remains `tcRecorded`, not
`tcVerified`.