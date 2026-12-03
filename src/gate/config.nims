# ── Axiom Gate Domain Integrity Guard (Local Invariant) ──
# Automatically applied when compiling files under src/gate/ per Nim's hierarchical config discovery rules.
# Runs independently of the root config.nims - no global config pollution.
import std/os

const projectRoot = thisDir() / "../.."

static:
  # Skip during hermetic bootstrap sandbox builds — the sandbox only compiles
  # the gateway, not the full CLI (bin/axiom-gate bootstrap protocol).
  # AXIOM_CI_PRESERVE_CACHE: CI verify-static runs official gate checks on a
  # fresh checkout (no bin/ax) — treat as bootstrap sandbox.
  if not existsEnv("AXIOM_HERMETIC_BUILDING") and
     not existsEnv("AXIOM_CI_PRESERVE_CACHE") and
     not fileExists(projectRoot / "bin/ax"):
    echo "\n[Integrity Violation] Core engine binary 'bin/ax' is missing."
    echo "[Security Guard] Quality gate runners cannot be compiled without the core infrastructure."
    echo "Run: nimble build"
    quit(1)

# Git hooks verification (read-only)
block:
  if not fileExists(projectRoot / ".git" / "hooks" / "pre-commit"):
    echo "WARNING: Git hooks not configured. Run: nimble hooks"
