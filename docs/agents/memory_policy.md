# Memory Policy

This file is **auto-generated** from `[memory_policy_markers]` in `src/gate/architecture_policy.lock`. Do not edit manually.

AGENTS.md must contain the following markers verbatim:

- **agents_ssot**: `All project policy/rules/conventions belong in AGENTS.md`
- **no_memory_records**: `Do not write to memory`

## Rationale

Project policy, rules, and conventions must live in `AGENTS.md`, not in agent session memory or ephemeral notes. These markers are enforced by the memory-policy lockfile at `src/gate/architecture_policy.lock`.
