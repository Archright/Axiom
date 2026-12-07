# Stage 1 — proof resource-exhaustion escalation canonical acceptance (2026-12-07)

**Scope**: record the canonical acceptance of the Stage 1 policy change. This
record covers the resource-exhaustion escalation contract, ADR-0053, and the
architecture procedure bullet, together with the formal-witness evidence PR
that they extend. No code, gate, status, exit code, certificate, or public
field is changed. This record does not claim a formal proof of the serde_json
`arbitrary_precision` untagged-enum witness; that lane remains `INFEASIBLE`.

**Decision**: `docs/adr/0053-resource-exhaustion-escalation.md`.
**Contract**: `docs/spec/proof_resource_exhaustion_contract.md`.
**Procedure**: `docs/agents/architecture.md` §1.1 (Verification Workflow).
**Predecessor evidence**: `docs/evidence/serde_json_ap_enum_formal_witness_2026-12-07.md`.

## 1. Merged artifacts

| PR | Merge commit | Merged at (UTC) | Scope |
|---|---|---|---|
| #1076 | `332fa0eb615208ca6853526c7b90a11eaa4df23e` | 2026-12-07T05:10:33Z | serde_json AP enum formal-witness contract and evidence |
| #1077 | `b5574b8d4359a16f670ff1895a411a87f936358b` | 2026-12-07T05:57:48Z | resource-exhaustion contract, ADR-0053, architecture §1.1 bullet |

The license attribution for the two formal-witness documents was added in
commit `f7a8f820212a6b45957b50a1b0bf15893735b24d` on PR #1076. The first merge
queue attempt failed on `license-scan`; the attributed commit passed the full
merge group and landed.

## 2. Merge-queue acceptance

GitHub merge queue is the admission authority. Both PRs passed the complete
merge-group workflow set before landing. The merge-group head of each PR is
the merge commit that landed on `main`.

```text
PR #1076 (merge-group head 332fa0eb)
  publication-integrity          success  run 47753725254
  axiom-operational-slice        success  run 47753725367
  bsec-integrity                 success  run 47753725300
  generation-acceptance          success  run 47753725204
  admission-gate                 success  run 47753725421
  probe-merge-queue              success  run 47753725182
  observer-manifest-consistency  success  run 47753725172
  trusted-writer-set             success  run 47753725311

PR #1077 (merge-group head b5574b8d)
  publication-integrity          success  run 47759434873
  axiom-operational-slice        success  run 47759434889
  bsec-integrity                 success  run 47759434757
  generation-acceptance          success  run 47759434672
  admission-gate                 success  run 47759434886
  probe-merge-queue              success  run 47759434759
  observer-manifest-consistency  success  run 47759434712
  trusted-writer-set             success  run 47759434872
```

## 3. Canonical main push acceptance

The canonical product observation is the main-branch push workflow set. All
three workflows completed successfully on both merge commits.

```text
main head 332fa0eb (PR #1076 merge commit)
  axiom-operational-slice   success  run 47754327350
  fresh-prove-observation   success  run 47754327451
  trusted-writer-set        success  run 47754327347

main head b5574b8d (PR #1077 merge commit)
  axiom-operational-slice   success  run 47760119765
  fresh-prove-observation   success  run 47760119768
  trusted-writer-set        success  run 47760119719
```

## 4. Local checks

The following local checks passed in the WSL clone:

- `make check-docs-text`: `docs-text-preflight: OK (0 warning(s))`
- `make doc-path-validator`: all documented paths valid
- `make local-verify-static`: PASS, 24 gates green

`make verify-contract` did not pass in the local WSL clone. The failing
subtargets were `documentation_first_gate_selftest` (`stderrOut` undeclared),
`unified_gate_runner_procs` (missing generated helper file), and `g7`
(`ax status` reported no gate history). These are local environment and
generated-artifact gaps that are independent of the policy documents. The
canonical `axiom-operational-slice` workflow executes the full contract
verification in the pinned CI environment and passed on both PR heads and on
both main merge commits. This record does not claim a local `make
verify-contract` pass; the canonical CI run is the authority for that target.

## 5. Decisions and boundaries

`AGENTS.md` was not modified. The policy is expressed in `docs/spec/`,
`docs/adr/0053-resource-exhaustion-escalation.md`, and the procedure bullet in
`docs/agents/architecture.md` §1.1.

No new gate, status, exit code, certificate, or public field was introduced.
The escalation default is deterministic, bounded, and preregistered. A
decomposed result is never described as a single end-to-end proof. A larger
resource envelope or an automatic decomposer is a separate EXPANSION.

The serde_json `arbitrary_precision` untagged-enum lane remains `INFEASIBLE`
at the formal-witness bound. Stage 2 is a preregistered drop-elision diagnostic
with expected terminal `INFEASIBLE`; it is delivered in a separate PR.

## 6. Follow-ups

The pre-existing scheduled `publication-integrity` secret-scan failure (run
`47723882925`, head `db3c8847`) remains an independent follow-up. It is not
caused by this change and was not part of this acceptance path. The local
`make verify-contract` environment gap is a separate local-tooling follow-up.