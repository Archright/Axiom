# ADR-0070: Capsule directory inventory verification

## Status

**Accepted - 2026-12-20.** Extends the capsule manifest digest wire
(ADR-0069) with on-disk inventory verification for #1174.

## Context

The manifest structural validator binds declared inventory entries, but a
capsule directory could still omit a listed file, carry an extra file, contain
a symlink, or have file bytes that do not match the manifest size/SHA-256.
The portable capsule contract (section 6 items 2-3) requires all of these to
fail closed as structural failures.

## Decision

Add `capsuleDirectoryProblem(capsuleRoot)` to `src/verification/cert_export.nim`:
read and validate `manifest.json`, walk the capsule root with `walkDir`,
reject symlinks and non-regular files, require exact equality between the
on-disk regular-file set (excluding root `manifest.json`) and the inventory
path set, and verify each inventory file's byte size and SHA-256. The
procedure is read-only and adds no CLI surface or authority.

## Consequences

- Missing, extra, symlinked, size-mismatched, or digest-mismatched capsule
  files fail closed with a specific structural reason.
- Per-axis claim assessment and external anchor checks remain separate work.
