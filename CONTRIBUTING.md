# Contributing to Axiom

Axiom is an **English-only** project. Code, comments, documentation, test
fixtures, data prose, CLI output, error messages, and all official GitHub
communication (issues, pull-request titles and bodies, reviews, and commit
messages) are written in English. This rule is defined in
[`docs/spec/english_only_policy.md`](docs/spec/english_only_policy.md) and
recorded in [`docs/adr/0045-english-only-canonical-main.md`](docs/adr/0045-english-only-canonical-main.md).

## Contribution surface

What you may change is governed by
[`config/repository_surface.json`](config/repository_surface.json), which
classifies every path as `PRODUCT`, `CONTROLLED`, or `FROZEN`:

- `PRODUCT` and `CONTROLLED` paths are ordinary contributions.
- `FROZEN` paths (`AGENTS.md`, `.github/**`, `src/gate/**`, `config/policy/**`,
  `.githooks/**`, and the other rules listed there) are **not** ordinary
  contributions. They change only through the audited trust-surface lane
  described below.

`config/repository_surface.json` is the single source of truth for these
classes; do not infer them from directory names.

## Required local verification and the landing path

Every change must pass the required status checks on ruleset `27097366`
(`admission-check`, `bsec-integrity`, `generation-acceptance`,
`axiom-operational-slice`, `publication-integrity`, `readiness-verdict`,
`verify-trusted-writer-set`) and then land through the **GitHub merge queue**
(the canonical landing is GitHub's native `MERGE` commit). `admission-check` is
published by the independent verifier App (id `5795152`); the other six are
Actions-app contexts (`15368`). Do not bypass required checks. A trust-surface
change is admitted by the same queue when its only App reasons are plain-path
`mismatch:` entries (ADR-0054 §4 — the App auto-admits), while a hard-fail
reason (for example a `tws_*` writer-set violation) takes the audited
break-glass lane instead, with an explicit, recorded authorization and an epoch
rotation where the policy requires one.

## Contributor License Agreement

Contributions are accepted under the Axiom SAL 1.0. Sign the applicable
agreement before contributing:

- [`CLA/Individual-CLA.md`](CLA/Individual-CLA.md)
- [`CLA/Corporate-CLA.md`](CLA/Corporate-CLA.md)

## Translation lineage

If a change includes a translation of existing text, it must follow
[`docs/spec/translation_lineage.md`](docs/spec/translation_lineage.md). A
translation is authorized by the contribution and review process; lineage
records the transformation, it does not by itself authorize one. The CLA
governs the rights; lineage does not replace the CLA.

## Language policy

The authoritative language policy is
[`docs/spec/english_only_policy.md`](docs/spec/english_only_policy.md). Where
that policy and this file disagree, the policy wins.
