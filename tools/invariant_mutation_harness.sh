#!/usr/bin/env bash
# tools/invariant_mutation_harness.sh — Runtime Canonical Integrity Invariant Verification
#
# Implements the G1 gap closure (AGENTS.md §0.9b Step 1): a mutation harness for
# protected RUNTIME invariants. Each mutant breaks one canonical integrity
# invariant; the oracle test must DETECT the break (test FAIL = mutant died).
#
# DEBT#428 extension (2026-11-21): the harness now mutates the CANONICAL ENGINE
# and proves DETECTION inside an isolated copy, instead of sed-ing tracked source
# in the caller's working tree.
#
# Isolation contract (enforced below, not delegated to the caller):
#   1. record baseline  — pin HEAD and require an empty Git status
#   2. copy             — archive that commit into a private temporary directory
#   3. mutate           — sed inside the copy only; each mutant asserts its own
#                         sentinel is present (a stale sed fails closed, it does
#                         not silently "kill" a mutant that was never applied)
#   4. detect           — compile, then run the oracle in the copy. Count only
#                         the mutant's designated assertion failure (#1282).
#   5. destroy          — remove the copy
#   6. re-verify        — caller HEAD and Git status must be unchanged
#
# Both oracles must pass on the pristine copy and again after all restores.
#
# Mutant coverage vs the three protected invariants (DEBT#428):
#   1. verified=true without evidence      → Mutant A (statusConsistentWithEvidence)
#   2. execution bundle digest ignored     → Mutant D (measuredBinaryDigest binding)
#   3. TrustCommit closure weakened        → Mutants B (identityDigest) + C (evidenceId)
#
# Exit codes:
#   0 = All mutants died (every protected invariant break was detected)
#   1 = A mutant survived, or the baseline, isolation or oracle evidence was invalid
#
# Env:
#   NIM_BIN          — Nim compiler (default: nim on PATH, else choosenim 2.2.10)
#   AXIOM_AX_BIN     — `bin/ax` needed by tests/config.nims; the copy gets a copy of it
#   MUTATION_HARNESS_DETECT=0 — deliberately disable detection to prove the
#                      harness is not vacuous (must exit 1)
#   MUTATION_HARNESS_TAMPER=1 — inject a mutation that breaks no invariant; the
#                      harness must report it UNDETECTED and exit 1

set -euo pipefail

NIM_BIN="${NIM_BIN:-$(command -v nim 2>/dev/null || echo "$HOME/.choosenim/toolchains/nim-2.2.10/bin/nim")}"
ORACLE="tests/unit/test_invariant_mutation_oracle.nim"
BUNDLE_ORACLE="tests/unit/bundle_digest_test.nim"

# Canonical-engine files mutated by this harness. All mutations happen inside the
# isolated copy; these paths are only ever READ in the caller's tree.
MUTANT_A_FILE="src/core/types/verification_tier.nim"
MUTANT_B_FILE="src/verification/certificate_verifier.nim"
MUTANT_C_FILE="src/core/trusted/trust_commit.nim"
MUTANT_D_FILE="src/verification/obligation/lean_kernel_boundary.nim"

DETECT="${MUTATION_HARNESS_DETECT:-1}"

COPY_DIR=""
BASELINE_HEAD=""
BASELINE_STATUS=""
FAILURES=0
KILLS=0
declare -A BASELINE_TEST_COUNTS=()

cleanup() {
    if [[ -n "$COPY_DIR" && -d "$COPY_DIR" ]]; then
        echo "[cleanup] Removing isolated copy: $COPY_DIR"
        rm -rf -- "$COPY_DIR" || fail "could not remove isolated copy: $COPY_DIR"
    fi
}
trap cleanup EXIT

fail() {
    echo ""
    echo "============================================"
    echo "❌ MUTATION HARNESS FAILED: $1"
    echo "============================================"
    exit 1
}

# ── Step 0: pre-flight ─────────────────────────────────────────
if ! command -v "$NIM_BIN" &>/dev/null; then
    fail "Nim binary not found at $NIM_BIN"
fi
if [[ ! -f "$ORACLE" ]]; then
    fail "Oracle test not found: $ORACLE"
fi
if [[ ! -f "$BUNDLE_ORACLE" ]]; then
    fail "Bundle-digest oracle test not found: $BUNDLE_ORACLE"
fi
for f in "$MUTANT_A_FILE" "$MUTANT_B_FILE" "$MUTANT_C_FILE" "$MUTANT_D_FILE"; do
    [[ -f "$f" ]] || fail "Mutation target missing: $f"
done

# ── Step 1: record baseline (fail closed on a dirty tree) ───────
echo "=== Baseline: record caller tree state ==="
BASELINE_HEAD=$(git rev-parse --verify HEAD)
BASELINE_STATUS=$(git status --porcelain=v1 --untracked-files=all)
echo "  HEAD:   $BASELINE_HEAD"
if [[ -n "$BASELINE_STATUS" ]]; then
    echo "$BASELINE_STATUS" | sed 's/^/  /'
    fail "baseline tree is dirty — refusing to run (git status --porcelain not empty)"
fi
echo "  worktree: clean"

# ── Step 2: isolated copy ──────────────────────────────────────
# Archive the pinned commit, not the live worktree or a second resolution of
# HEAD. No untracked or ignored artifacts are carried over.
echo ""
echo "=== Isolation: materialize baseline HEAD into a throwaway copy ==="
TEMP_ROOT=$(cd -- "${TMPDIR:-/tmp}" && pwd -P) || fail "temporary directory is not accessible"
case "$TEMP_ROOT/" in
    "$(pwd -P)/"*) fail "temporary directory must be outside the repository" ;;
esac
COPY_DIR=$(mktemp -d "$TEMP_ROOT/axiom_mutation.XXXXXXXX")
git archive "$BASELINE_HEAD" | tar -x -C "$COPY_DIR" || fail "git archive extraction failed"
echo "  copy: $COPY_DIR"

# tests/config.nims hard-requires bin/ax (security guard: test suites cannot run
# without validating the core artifact) and it is gitignored, so seed the copy.
AX_BIN="${AXIOM_AX_BIN:-bin/ax}"
if [[ ! -f "$AX_BIN" || ! -x "$AX_BIN" ]]; then
    fail "core artifact '$AX_BIN' missing or not executable (run: make ci-compile-ax or nimble build)"
fi
mkdir -p "$COPY_DIR/bin" "$COPY_DIR/build/tmp"
cp "$AX_BIN" "$COPY_DIR/bin/ax"

# ── Oracle runner ──────────────────────────────────────────────
NIMCACHE="$COPY_DIR/build/nimcache/mutation_harness"

# Millisecond clock for stage accounting. GNU date is already required above
# (sha256sum), so %N is available; the fallback keeps this working on a clock
# without it (integer seconds) rather than failing the harness over telemetry.
now_ms() {
    local ns
    ns=$(date +%s%N 2>/dev/null) || { echo $(( $(date +%s) * 1000 )); return; }
    case "$ns" in
        *N) echo $(( $(date +%s) * 1000 )) ;;
        *) echo $(( ns / 1000000 )) ;;
    esac
}

# run_in_copy compiles AND runs the oracle, so a single number cannot say
# whether the isolated copy's cold nimcache (it lives under the mktemp COPY_DIR,
# which is a fresh path every run and therefore never reusable) or the oracle's
# own runtime dominates. Each call emits one [STAGE] line with both halves; the
# Makefile surfaces these before deleting the lane log.
run_in_copy() { # <test path> <label> [<expected failed test> <expected check>]
    local test_path="$1" label="$2" expected_test="${3:-}" expected_check="${4:-}"
    local exe="$COPY_DIR/build/tmp/mut_oracle" out rc=0 line passed=0
    local -a failed_tests=() failed_checks=()
    local baseline_count="${BASELINE_TEST_COUNTS[$test_path]:-}"
    local t_c0 t_c1 t_r0 t_r1 compile_ms run_ms

    # A successful status without a freshly linked executable is not a build.
    rm -f -- "$exe" || fail "$label: could not clear previous oracle executable"
    t_c0=$(now_ms)
    out=$(cd "$COPY_DIR" && AXIOM_HERMETIC_BUILDING=1 "$NIM_BIN" c --hints:off --skipUserCfg \
            --nimcache:"$NIMCACHE/${test_path##*/}" -o:"$exe" "$test_path" 2>&1) || rc=$?
    t_c1=$(now_ms)
    compile_ms=$(( t_c1 - t_c0 ))
    if (( rc != 0 )); then
        printf '%s\n' "$out"
        fail "$label: oracle compilation failed (exit $rc) — not a kill"
    fi
    [[ -f "$exe" && -x "$exe" ]] || fail "$label: compiler produced no executable — not a kill"

    # Pinned Nim unittest formats check failures and exceptions differently.
    # Collect runtime evidence only, with all result lines enabled and no color.
    t_r0=$(now_ms)
    out=$(cd "$COPY_DIR" && env -u NIMTEST_ABORT_ON_ERROR NIMTEST_COLOR=never \
            NIMTEST_OUTPUT_LVL=PRINT_ALL TMPDIR="$COPY_DIR/build/tmp" "$exe" 2>&1) || rc=$?
    t_r1=$(now_ms)
    run_ms=$(( t_r1 - t_r0 ))
    echo "  [STAGE] $label compile=$(( compile_ms / 1000 ))s run=$(( run_ms / 1000 ))s"
    while IFS= read -r line; do
        case "$line" in
            "  [OK] "*) passed=$((passed + 1)) ;;
            "  [FAILED] "*) failed_tests+=("$line") ;;
            *": Check failed: "*) failed_checks+=("$line") ;;
            "  [SKIPPED] "*|*[Uu]"nhandled exception:"*)
                printf '%s\n' "$out"
                fail "$label: skipped test or runtime exception — not a kill"
                ;;
        esac
    done <<< "$out"

    if [[ -n "$baseline_count" ]] && (( passed + ${#failed_tests[@]} != baseline_count )); then
        printf '%s\n' "$out"
        fail "$label: oracle did not complete the baseline test set (exit $rc) — not a kill"
    fi
    if (( rc == 0 && passed > 0 && ${#failed_tests[@]} == 0 && ${#failed_checks[@]} == 0 )); then
        BASELINE_TEST_COUNTS[$test_path]=$passed
        echo "  ✅ $label: PASS ($passed tests)"
        return 0
    fi
    if [[ -n "$expected_test" && "$rc" == 1 &&
          ${#failed_tests[@]} == 1 && ${#failed_checks[@]} == 1 &&
          "${failed_tests[0]}" == "  [FAILED] $expected_test" &&
          "${failed_checks[0]}" == "    $COPY_DIR/$test_path("*"): Check failed: $expected_check" ]]; then
        echo "  ✅ $label: KILLED ($passed passed, 1 intended assertion failed)"
        printf '     | %s\n' "${failed_tests[0]}" "${failed_checks[0]}"
        return 1
    fi
    printf '%s\n' "$out"
    fail "$label: unexpected oracle result (exit $rc) — not a kill"
}

# snapshot/restore keep the pristine bytes of a mutant target and verify the
# restore by CONTENT hash. A bare `cmp` after copying the pristine file back
# would be tautological; the hash is taken before any mutation exists.
snapshot() {
    local src="$COPY_DIR/$1" base
    base="$(basename "$1")"
    cp "$src" "$COPY_DIR/.snapshot_$base"
    sha256sum "$src" | cut -d' ' -f1 > "$COPY_DIR/.snapshot_$base.sha256"
}

restore() {
    local src="$COPY_DIR/$1" base actual expected
    base="$(basename "$1")"
    cp "$COPY_DIR/.snapshot_$base" "$src" || return 1
    actual=$(sha256sum "$src" | cut -d' ' -f1) || return 1
    expected=$(cat "$COPY_DIR/.snapshot_$base.sha256") || return 1
    [[ -n "$expected" && "$actual" == "$expected" ]]
}

# apply_mutant <file> <sed-expr> <sentinel> <label>
# Require exactly one new sentinel so a stale or ambiguous edit cannot score.
apply_mutant() {
    local file="$1" expr="$2" sentinel="$3" label="$4" matches
    if grep -Fq -- "$sentinel" "$COPY_DIR/$file"; then
        fail "$label: baseline already contains $sentinel in $file"
    fi
    sed -i "$expr" "$COPY_DIR/$file"
    matches=$(grep -Fc -- "$sentinel" "$COPY_DIR/$file") || matches=0
    [[ "$matches" == 1 ]] || fail "$label: expected one mutation in $file, found $matches"
}

# ── Negative control: unmutated copy must be GREEN ─────────────
echo ""
echo "=== Negative control: baseline copy (no mutant) must PASS ==="
run_in_copy "$ORACLE" "baseline oracle"
run_in_copy "$BUNDLE_ORACLE" "baseline bundle oracle"

if [[ "$DETECT" == "0" ]]; then
    echo ""
    echo "============================================"
    echo "✅ NEGATIVE CONTROL: detection disabled (MUTATION_HARNESS_DETECT=0)"
    echo "============================================"
    echo "The unmutated copy passes. Exiting nonzero without scoring any mutants."
    exit 1
fi

# ── Tamper control: a mutation that cannot be detected must SURVIVE ──
# A neutral comment changes the file but breaks no invariant. If the harness
# scored this as "detected", detection would be noise rather than discrimination.
if [[ "${MUTATION_HARNESS_TAMPER:-0}" == "1" ]]; then
    echo ""
    echo "=== TAMPER CONTROL: neutral mutation on $MUTANT_A_FILE ==="
    snapshot "$MUTANT_A_FILE"
    printf '\n# AXIOM_TAMPER_NEUTRAL\n' >> "$COPY_DIR/$MUTANT_A_FILE"
    grep -q 'AXIOM_TAMPER_NEUTRAL' "$COPY_DIR/$MUTANT_A_FILE" \
        || fail "tamper control: neutral mutation did not apply"
    run_in_copy "$ORACLE" "tamper control (neutral comment)"
    restore "$MUTANT_A_FILE" || fail "tamper control: restore by content hash failed"
    echo "❌ UNDETECTED: tamper control (neutral mutation) survived"
    exit 1
fi

# ── Mutant runner ──────────────────────────────────────────────
run_mutant() { # <file> <sed-expr> <sentinel> <oracle> <label> <invariant> <test> <check>
    local file="$1" expr="$2" sentinel="$3" oracle="$4" label="$5" invariant="$6"
    echo ""
    echo "=== $label — $invariant ==="
    snapshot "$file"
    apply_mutant "$file" "$expr" "$sentinel" "$label"
    echo "  mutated: $file"
    if run_in_copy "$oracle" "$label" "$7" "$8"; then
        echo "  ❌ UNDETECTED: $label survived — the protected invariant is NOT enforced"
        FAILURES=$((FAILURES + 1))
    else
        KILLS=$((KILLS + 1))
    fi
    restore "$file" || fail "$label: $file did not return to its pre-mutation content"
}

# 1. verified=true without evidence
run_mutant "$MUTANT_A_FILE" \
    's/return ev\.z3Passed and ev\.leanVerified/return ev.z3Passed or ev.leanVerified  # AXIOM_MUTANT_A/' \
    'AXIOM_MUTANT_A' "$ORACLE" "Mutant A" \
    "verified=true without evidence (certGreen without dual z3 AND lean)" \
    'certGreen with only Z3 evidence is rejected' 'statusConsistentWithEvidence(badCert) == false'

# 3a. TrustCommit closure weakened — identity digest no longer binds the cert
run_mutant "$MUTANT_B_FILE" \
    's/if storedDigest\.len == 0 or rebuilt != storedDigest:/if storedDigest.len == 0 and rebuilt != storedDigest:  # AXIOM_MUTANT_B/' \
    'AXIOM_MUTANT_B' "$ORACLE" "Mutant B" \
    "TrustCommit closure weakened (identityDigest recompute not enforced)" \
    'tampered identityDigest is rejected (ccsIdentityDigestMismatch)' 'res.status == ccsIdentityDigestMismatch'

# 3b. TrustCommit closure weakened — evidenceId no longer binds embedded content
run_mutant "$MUTANT_C_FILE" \
    's/let expectEvidence = computeEvidenceId(c\.claim, c\.solverInvocation, c\.certificateDigest)/let expectEvidence = c.evidenceId  # AXIOM_MUTANT_C/' \
    'AXIOM_MUTANT_C' "$ORACLE" "Mutant C" \
    "TrustCommit closure weakened (evidenceId content binding dropped)" \
    'TrustCommit with mismatched evidenceId is rejected' 'not result.ok'

# 2. execution bundle digest ignored
run_mutant "$MUTANT_D_FILE" \
    's/let leanDigest = measuredBinaryDigest(leanPath)/let leanDigest = ""  # AXIOM_MUTANT_D/' \
    'AXIOM_MUTANT_D' "$BUNDLE_ORACLE" "Mutant D" \
    "execution bundle digest ignored (lean binary content dropped from fingerprint)" \
    'different lean binary bytes produce different digests' 'digest1 != digest2'

# ── Post-mutant control ────────────────────────────────────────
# Every mutant is restored above; if the oracle is still red, a failed restore
# (not detection) explains the earlier failures.
echo ""
echo "=== Post-mutant control: restored copy must PASS again ==="
run_in_copy "$ORACLE" "restored oracle"
run_in_copy "$BUNDLE_ORACLE" "restored bundle oracle"

# ── Step 6: re-verify baseline unchanged ───────────────────────
echo ""
echo "=== Baseline recheck: caller tree must be unchanged ==="
POST_HEAD=$(git rev-parse HEAD)
POST_STATUS=$(git status --porcelain=v1 --untracked-files=all)
RECHECK_OK=true
if [[ "$POST_HEAD" != "$BASELINE_HEAD" ]]; then
    echo "  HEAD drifted: $BASELINE_HEAD → $POST_HEAD"
    RECHECK_OK=false
fi
if [[ "$POST_STATUS" != "$BASELINE_STATUS" ]]; then
    echo "  tree state drifted:"
    echo "$POST_STATUS" | sed 's/^/  /'
    RECHECK_OK=false
fi
[[ "$RECHECK_OK" == true ]] || fail "baseline tree changed during the harness run"
echo "  HEAD:     $POST_HEAD (unchanged)"
echo "  worktree: clean (unchanged)"

if [[ $FAILURES -ne 0 ]]; then
    fail "$FAILURES mutant(s) survived — the harness is theater"
fi

echo ""
echo "============================================"
echo "✅ All $KILLS mutants died — harness PASSED"
echo "============================================"
echo ""
echo "Coverage (DEBT#428 protected invariants):"
echo "  verified=true without evidence   → Mutant A detected"
echo "  execution bundle digest ignored  → Mutant D detected"
echo "  TrustCommit closure weakened     → Mutants B and C detected"
exit 0
