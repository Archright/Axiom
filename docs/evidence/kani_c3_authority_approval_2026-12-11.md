# Kani C3 Authority Approval — 2026-12-11

Status: recorded before the code/documentation commits for this landing.
Authority: human operator / Architect (`wintrover`).
Recorded by: agent, from the in-session instruction quoted below.

## Instruction

> Reorder the todo list and proceed with parallel subagents.
> Fully approve the parts that require authority.

(English translation; the in-session instruction was in Korean.)

## Approved decisions

1. **Contract §7 option (a).** Amend
   `docs/spec/kani_c3_refutation_contract.md` §7 to name the actual canonical
   composition (`renderLegacyReport(runResult, preRun, projections)` followed by
   `persistAxProofState(statePath, reportJson)`) instead of requiring the
   `renderPersist` symbol. The §7 acceptance bullets remain unchanged.
2. **Quirk index.** Add the Kani C3 quirks entry to the AGENTS.md-linked
   canonical quirk list at `docs/agents/constitution_details.md` §0.5b, pointing
   to `docs/spec/kani_c3_refutation_quirks.md`. `AGENTS.md` itself is not
   mutated; its §0.5 `List:` link is the existing index authority.
3. **Controlled workflow / trust-surface landing.** Modify
   `.github/workflows/axiom-operational-slice.yml` to add the sibling
   `kani-c3-refutation` job and join it to `readiness-verdict` with a positive
   equality assertion. The change lands through the Architect-required manual
   trust-surface lane, not auto-merge. No new required check and no
   `admission-check`/VS-0 job-universe change.
4. **Trusted-checker closure update.** Re-derive and update
   `config/trusted_checker_closure.json` for the modified pinned files and the
   new lane module under the documented controlled procedure.
5. **Authority-required implementation.** Full approval for the permission-gated
   parts of this bounded Kani C3 landing, including the contract/quirks/CI
   changes above.

## Boundaries

- Readiness does **not** flip: Rust trust-boundary rows remain as-is; no Kani
  readiness row, no `R1.json` promotion, no general Rust support.
- No host toolchain SHA-pinning claim; the lane remains `tcRecorded`, not
  `tcVerified`.
- No `AGENTS.md` edit and no `config.nims`/import-encapsulation-gate edit.
- Blanket approval does **not** satisfy the MUST-T2a per-PR merge delegation.
  Before any agent-executed merge, a separate point-in-time delegation naming
  the PR and command must be recorded. If it is not recorded, the human
  operator executes the manual merge command.
- This record is evidence of authority, not a new policy. `AGENTS.md` and
  `docs/agents/` remain the governing SSOT.