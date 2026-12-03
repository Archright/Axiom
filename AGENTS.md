# Axiom Agent Instructions

> **What this file defines**: AGENTS.md is the constitution that specifies **what is true · what is permitted · who holds authority · what counts as complete**. It is not a document that teaches "how to execute."
> **Residency criterion**: The only sentences that remain in this file are **Fact · Invariant · Authority · Acceptance/Failure**. Procedure · Tool · Checklist · Rationale · Example do not exist in this file; their full text is carried by `docs/agents/`.
> **One-way structure**: AGENTS.md defines, and `docs/agents/` references it — reverse references are not permitted.
> Measurement · audit · history · generated data follow the §5 SSOT locations. When an authoritative calculation exists, AGENTS.md must not duplicate its current value.

---

## §-1. Agent Modification Restrictions (ABSOLUTE RULE)

The following files are **immutable without the explicit approval of the human architect**:

- `src/gate/runners/import_encapsulation_gate.nim` + the `config.nims` importEncapsulation block
- `AGENTS.md`

Without an explicit instruction from the human architect, an agent must **not modify, bypass, or invalidate** these files. Violation = immediate task failure.

---

<!-- AGENTS.md is the primary SSOT. This file and every document under docs/agents/
     form a single logical SSOT. -->

---

## §0. CONSTITUTION

### 0.1 Project Purpose

For the supported range of the Nim kernel, Axiom is a developer CLI that provides deterministic verification results, assurance grades, and locally reproducible verification artifacts (v1 product contract: [docs/spec/productization_contract.md]). The Reasoning Ledger normalizes **[hypothesis-attempt-evidence]** into a tamper-proof certificate. **Zero-Footprint Integrity** + **CLI First** are the founding principles.

### 0.2 First-Principles Elegance

Every change must satisfy **Ideal** (prevention at compile time), **Elegant** (language-native tooling), **Fundamental** (no hard-coded exceptions), and **Deterministic** (same input → same output). An agent has **no authority** to lower the design grade. Unavoidable compiler quirks are documented in `docs/spec/` per §0.5.

### 0.2a Legislator LLM-Only Obligation (HARD RULE)

The Legislator persona's invariants are written **only via the Leanstral API** — local LLMs, other external LLM APIs, and static heuristics are forbidden. `docs/spec/legislator_llm_only_policy.md`.

### 0.3 Trust Boundary (HARD RULE)

Do not bypass the trust boundary or the authoritative contract in order to "unblock"; follow the documented contract. Full: [constitution_details §0.3](docs/agents/constitution_details.md).

### 0.4c Memory Policy Markers (HARD RULE)

- **Do not write to memory**
- **All project policy/rules/conventions belong in AGENTS.md**

Policy exists only in AGENTS.md + `docs/agents/`. See [docs/agents/memory_policy.md].

### 0.5 Documentation-First (HARD RULE)

Before any system-level change, read the official documentation first and record the documentation link in the commit/issue. **Quirk Mandate**: a discovered language, compiler, or toolchain quirk must be documented in `docs/spec/<topic>_quirks.md` and referenced here. List: [constitution_details §0.5b](docs/agents/constitution_details.md).

### 0.5c Debt & QUIRK Markers (HARD RULE)

An ID-less softened expression (`// quirk`, `// hack`) blocks the build — only the double binding `QUIRK(DEBT#xxx)` + `{.axiomDebt: "DEBT#xxx", kind: "quirk".}` is allowed. Do not remove or modify a tracked marker (its GitHub Issue, `DEBT#xxx`). Enforcement: `architecture_invariants.nim` + the offline `debt_marker_gate.nim`; issue/marker drift is observed by the non-required `debt_issue_reconciler`.

### 0.6 Static-First & Code Policy

- **Static-Analysis-First (judgment·verification)**: prioritize judgments and verifications that are statically decidable; runtime (CI, tag push, execution evidence) is responsible only for items that cannot be static. On disagreement, do not deny the observation — calibrate the static model to the observation.
- Core: `func` + `{.raises: [].}` by default; `proc` only at the I/O boundary + `{.axiomEffect: IoEffect.}`.
- Concurrency: only malebolgia (CPU, values only) and asyncdispatch/startProcess (I/O) are allowed; `spawn` + `ref object` forbidden.
- Binaries: Git LFS required (≤10KB icon/logo exempt). Full: [constitution_details §0.6–0.6b](docs/agents/constitution_details.md).

### 0.7 Business-Limited Test Scope

Only the business scenarios in `tests/gateway/*.feature` — exclude compiler-guaranteed behavior. [§0.7](docs/agents/constitution_details.md)

### 0.8 Stub-File Prohibition

A stub (`check true` density >50%) → gate FAIL + work rejected; an agent deletes its own stubs. [§0.8](docs/agents/constitution_details.md)

### 0.9 Theater Prohibition (HARD RULE)

**Theater** = pretending to guarantee / pretending to show while guaranteeing nothing (always pass · swallowed failure · disguised stub · empty proof · dead gate · unenforced claim). Introducing it = task failure. A discovered theater **must** be registered as a GitHub Issue with a `DEBT#NNN` title anchor and the `debt`/`source:theater_audit`/`kind:theater` labels (category `Theater/...`, source `theater_audit`) — never patch it silently. A fail-open path is not theater only when it is documented in `docs/spec/` and logged at runtime.

### 0.9a Theater Registry Schema

Do not add theater/masking behavior. Adhere to the debt Issue Form schema (`docs/spec/debt_issue_registry_contract.md`): the required fields, labels, and `DEBT#NNN` anchor — file+symbol+contentHash match → 0-token skip.

### 0.9b Terminating Infinite Regress (HARD RULE)

"Who verifies the verifier?" → **Triple-Closure**: external mutation harness → human audit of `static_gate_scanner.nim` (a small, pure TCB) → orthogonal language (Nim→Nim, Lean 4→Lean). Skipping any one step = task failure. Full: [constitution_details §0.9b](docs/agents/constitution_details.md).

### 0.10 Decision Binding (HARD RULE)

A change is bound to the committed decision/policy; do not bypass it without a waiver (`config/decision_binding.waiver.toml`). Full: [docs/spec/decision_binding_framework.md].

### 0.11 Lexicon (HARD RULE)

Domain terms cannot be found by internet search; answer from the `src/` / `docs/spec/` SSOT with source evidence; numbers come from the `data/baseline.json` original-calculation path.

- **VKD** — the fraction of VKS symbols that receive deep verification; canonical density projection ONLY (historical/cached values carry no authority). [docs/spec/verification_density.md]
- **VKS** — the verifiable kernel scope after exemptions are applied (canonical number: the above doc + `data/baseline.json`).
- **ASI** — information-weighted stability index (`src/core/types/asi_types.nim`); `coverageRatio`/`rigorScore` are auxiliary and separate from VKD.

### 0.12 Product Contract & Vertical-Slice First (HARD RULE)

**The product contract and acceptance criteria precede implementation** — work whose scope and terminal outcome are not defined does not begin implementation. Committed contracts and customer-facing vertical slices lead, not subsystem completeness.

Invariants: do not build subsystems merely for elegance, reuse, theory, or future need; minimal change first; defer when not customer-relevant; slice-first only when it is a verified precondition for correctness, integrity, reproducibility, and determinism. Unit tests, architectural quality, and coverage do **not** prove product readiness — an end-to-end contract is required.

Questions before implementation and each judgment procedure: [constitution_details §0.12](docs/agents/constitution_details.md).

#### Product Contract SSOT

`docs/spec/productization_contract.md` + `config/readiness_policy.json` + `tools/readiness_evaluator.nim` define the scope. On conflict: preserve the contract → minimal change → defer what is unrelated → explicitly amend the contract before expanding. Every new public surface/metric/artifact/claim is justified by the contract or an approved amendment.

---

## §1. ARCHITECTURE

- CLI-first; MCP/IDE interfaces are an extension, not the core.
- Preserve layer boundaries and canonical sources of truth; no duplicated semantic state.
- Core verification logic stays deterministic and in a state of limited side effects.
- Hermetic build/gate integrity rules are mandatory (§-1).
- Do not add a new architecture layer without a committed product contract (§0.12).
- Detailed architecture and decisions: [docs/agents/architecture.md](docs/agents/architecture.md) + `docs/spec/`.

---

## §2. RULES & WORKFLOW

- Before editing, load the relevant repository instructions and apply GUARDIAN before the change ([docs/agents/core_rules.md](docs/agents/core_rules.md)).
- A commit is accepted only if it passes the project's mandatory gates — gate bypass or passing without an audit trail is forbidden.
- Merge (landing) authority is GitHub — the canonical record of a PR landing is the GitHub-native MERGE commit.

### 2.1 Feature-Work Branch Policy (HARD RULE)

Non-trivial implementation is performed only on a dedicated workstream branch. Source mutation on `main` is forbidden. Never reset, discard, stash, or overwrite uncommitted changes on `main` (preserve, then switch). Completion entails machine verification — a claim of "done" is not evidence. Procedure: [docs/agents/task-process.md](docs/agents/task-process.md).

### 2.2 Work Scope & Completion Policy

**The final result is authoritative** — it is complete only when proven with evidence. **Scope is closed** — a discovery outside scope is a Follow-up and does not justify expansion. **Discovery ≠ authority** (an observation is neither a task nor an authorization). **No opportunistic refactoring.** **Completion is machine verification** — completion cannot be claimed without command → observation → pass/fail. Full: [docs/agents/task-process.md](docs/agents/task-process.md).

### 2.3 GitHub Actions & Merge-Admission Observation Contract (HARD RULE)

- **Per-output authority**: each controlled state/artifact has exactly one declared authority, and adapters/reporters are not authorities (`Authority ≠ Adapter`).
- **The authority of merge-admission is GitHub** (ruleset · required checks · queue · merge); success at another layer does not substitute for GitHub's judgment.
- If there are 0 required checks, it is **UNKNOWN / NOT READY** — do not interpret it as SUCCESS.
- Do not claim merge-admission completion from a single observation layer (L1) alone.

Full: [docs/agents/merge_admission_observation.md](docs/agents/merge_admission_observation.md).

### 2.4 Credential Authority (HARD RULE)

External credentials only via native clients (GitHub = `gh auth`). Discovering, reading, copying, or exporting by scanning the filesystem, dotfiles, environment variables, keyrings, shell history, or secret paths is **forbidden**. Native auth failure = report and STOP (discovery is never an alternative means). Explicitly provisioned secrets are not discovery targets.

### 2.5 CI Self-Bootstrap Bottleneck (HARD RULE)

**Do not partially modify a live execution boundary in place and mix states** — a change must land as a coherent generation transition. Every CI change, regardless of size, follows this invariant.

Do not reduce or omit procedure·verification on your own judgment that it is "a small change" — authority comes only from an explicit user instruction. Do not assume correctness on grounds of simplicity, and invalidating an invariant requires an explicit decision. A tombstone holds no authority or exemption (it is only a historical record). Never permanently remove an existing execution boundary from an irreversible state.

Full: [docs/agents/ci_epoch_cutover.md](docs/agents/ci_epoch_cutover.md).

### 2.6 Change Invariant Protocol (HARD RULE)

**Do not change an execution boundary while authority · state transition · failure semantics · proof are undefined.**

- There is one producing authority per artifact — if an authority already exists, consume it rather than adding one. An execution is not an artifact/state, and re-execution does not unnecessarily change identity.
- Do not bypass a contract break with implementation — maintain the invariant with a minimal structural change. Do not claim completion from code/test success alone; **mechanical observation evidence** is required.

Full: [docs/agents/authority_invariant_protocol.md](docs/agents/authority_invariant_protocol.md).

### 2.7 Workspace & Branch Policy (HARD RULE)

The purpose invariants are only **I1 workstream isolation** (do not intrude on another workstream's workspace) and **I2 deterministic convergence** (GitHub merge authority → main). The mechanisms below do not substitute for the purpose.

- **The protected object is the `main` branch, not the main clone directory.** Source mutation on `main` is forbidden, but switching to a topic branch within the clone and working there is a normal path (clone-first). Work in the current clone without creating a new workspace.
- **A session is only an executor, not an owner** — there is no claim·lease·heartbeat·SessionEnd ownership protocol.
- Detail: [docs/agents/rules_workflow.md](docs/agents/rules_workflow.md), [docs/agents/operations.md](docs/agents/operations.md).

## §3. ENVIRONMENT (BUILD & TOOLCHAIN)

- Use the repository's pinned Nim/Lean/toolchain versions (Nim 2.2.10; Lean via elan).
- Use the documented build/test commands; mandatory local verification must pass before submission.
- CI/deployment detail is defined in [docs/agents/operations.md](docs/agents/operations.md).

---

## §4. GUARDIAN

- Validate a change against the committed product contract·invariants; preserve the canonical SSOT; no duplicated semantic state.
- Narrow the claim rather than widen the product claim (§0.12). Explicit types · explicit state transitions · pure projection · canonical serialization.
- Unverifiable/stale evidence = fail closed. Preserve the vertical-slice scope; defer future-oriented abstraction.
- Do not bypass a gate without an audit trail. On theater suspicion: mutation harness → scanner audit → independent build (§0.9b).

Full: [docs/agents/core_rules.md](docs/agents/core_rules.md) — AGENTS.md + core_rules.md = a single logical SSOT.

## §5. SSOT LOCATIONS

| Layer | Content |
|---|---|
| AGENTS.md + docs/agents/ | Persistent rules, invariants, prohibitions |
| docs/spec/ | Contracts, Claim/Attestation/Certificate semantics, VKD definition, CLI/exit semantics |
| config/ | Policy, thresholds, waivers |
| data/ | Measurements, baselines, evidence, trajectories (NOT debt intent; `data/debt_registry.json` is retired) |
| GitHub Issues | Debt intent/lifecycle (`DEBT#NNN` anchor + labels); NOT code state or evidence |
| docs/audit/ | Generated projections; per-point-in-time audits, verdicts |
| docs/history/ | Historical grounds (revision history = git) |
| docs/evidence/ | Execution evidence (observation·verification records) |

**Rule**: Never place measurements, historical conclusions, or generated data in AGENTS.md. When an authoritative calculation exists, AGENTS.md must not duplicate its current value.
