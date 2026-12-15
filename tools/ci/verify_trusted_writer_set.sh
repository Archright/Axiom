#!/usr/bin/env bash
#
# verify_trusted_writer_set.sh — TrustedWriterSet equality gate (ADR-0022 §4,
# E2). Verifies that the set of repository workflows holding `contents: write`
# is EXACTLY the declared TrustedWriterSet (config/trusted_writer_set.json).
#
# TrustedWriterSet (ADR-0022 §4):
#   ALL workflows with contents:write  ⊆  TrustedWriterSet
#   TrustedWriterSet = { <trustedWriterWorkflow>@trustedAdmissionWorkflowSha }
# This script computes the observed set from .github/workflows/*.yml and
# asserts EXACT set equality (every observed member must be in the declared
# set AND every declared member must be observed) — a deviation in either
# direction fails (fail-closed).
#
# Parsing: .github/workflows/*.yml is scanned with a minimal line parser
# (grep/awk-style; yq/jq for the set file) — matching the publication_scope
# gate's hand-rolled parser philosophy. NO python. A `contents: write` line in
# the top-level `permissions:` block marks the workflow as a trusted-writer
# candidate; a job-scoped `jobs.<id>.permissions` block granting the same is
# observed separately (DEBT#557). The blob sha is derived with `git rev-parse
# HEAD:<workflow-path>` — never a worktree/pr-head file.
#
# Usage:
#   verify_trusted_writer_set.sh [--main-root <dir>] [--expect <count>]
#                                [--require-declared-jobs]
#
# Job-level observation (DEBT#557, ADR-0049):
#   * the top-level identity check below is unchanged;
#   * explicit `jobs.<id>.permissions` blocks granting `contents: write` are
#     observed as `<workflow-rel>#<job>` (the column-0-only defect of the
#     original parser is fixed);
#   * absolute job closure is enforced when `trustedWriterJobs` is present and
#     non-empty (the human rotation switch, ADR-0049 §0.1 step 4) or when
#     --require-declared-jobs is passed (fixture / required-declared mode);
#   * otherwise the observed job-level grants are printed as a NOTE only, so a
#     live tree whose grants are not yet declared stays green.
#
# Exit codes:
#   0 — observed TrustedWriterSet == declared TrustedWriterSet (exact)
#   1 — mismatch (fail-closed; difference printed to stderr)
#   2 — usage/environment/configuration error (missing root, unparsable set
#       file, malformed entry, unknown argument — also fail-closed)
#
# Deterministic: same inputs → same verdict. No network, no writes.

set -euo pipefail

MAIN_ROOT=""
EXPECT_COUNT=""
REQUIRE_DECLARED_JOBS=0

usage() {
  echo "usage: verify_trusted_writer_set.sh [--main-root <dir>] [--expect <count>] [--require-declared-jobs]" >&2
  exit 2
}

is_oid() { [[ "$1" =~ ^[0-9a-f]{40}$ ]]; }

has_line() {
  [ -n "$1" ] && printf '%s\n' "$1" | grep -qxF "$2"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --main-root) MAIN_ROOT="${2:?--main-root requires a directory}"; shift 2 ;;
    --expect) EXPECT_COUNT="${2:?--expect requires a count}"; shift 2 ;;
    --require-declared-jobs) REQUIRE_DECLARED_JOBS=1; shift ;;
    *) usage ;;
  esac
done

if [ -n "$MAIN_ROOT" ]; then
  [ -d "$MAIN_ROOT" ] || {
    echo "verify_trusted_writer_set: main root '$MAIN_ROOT' is not a directory" >&2
    exit 2
  }
  ROOT="$MAIN_ROOT"
else
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
fi
cd "$ROOT"

[ -d .github/workflows ] || {
  echo "verify_trusted_writer_set: .github/workflows missing under $ROOT (configuration error — fail closed)" >&2
  exit 2
}

# ── 1. Declared TrustedWriterSet (config/trusted_writer_set.json). Full-line
# `//` documentation comments are stripped before jq parsing (same convention
# as config/executor_authority.json). Unparsable = configuration error (2).
SET_FILE="$ROOT/config/trusted_writer_set.json"
[ -f "$SET_FILE" ] || {
  echo "verify_trusted_writer_set: set file missing: $SET_FILE (configuration error — fail closed)" >&2
  exit 2
}
STRIPPED="$(sed -E 's|^[[:space:]]*//.*$||' "$SET_FILE")"
if ! DECL_WF="$(printf '%s' "$STRIPPED" | jq -r '.trustedWriterWorkflow' 2>/dev/null)" \
   || ! DECL_SHA="$(printf '%s' "$STRIPPED" | jq -r '.trustedAdmissionWorkflowSha' 2>/dev/null)" \
   || [ -z "$DECL_WF" ] || [ -z "$DECL_SHA" ]; then
  echo "verify_trusted_writer_set: cannot parse TrustedWriterSet from $SET_FILE (configuration error — fail closed)" >&2
  exit 2
fi
is_oid "$DECL_SHA" || {
  echo "verify_trusted_writer_set: malformed trustedAdmissionWorkflowSha '$DECL_SHA' in $SET_FILE (configuration error)" >&2
  exit 2
}
# TrustedWriterWorkflow is declared, not hardcoded: any path is accepted as
# long as it is exactly what config/trusted_writer_set.json declares. The
# equality check below (observed ⊆ declared ∧ declared ⊆ observed) is the
# enforceable contract — a workflow file must be in the declared set to hold
# contents:write at all (ADR-0022 §4).
case "$DECL_WF" in
  .github/workflows/*.yml) : ;;
  *)
    echo "verify_trusted_writer_set: declared trustedWriterWorkflow '$DECL_WF' is not a .github/workflows/*.yml path (configuration error)" >&2
    exit 2
    ;;
esac

# ── 1b. Declared job-level writer set (optional `trustedWriterJobs`). An
# absent field and an empty array are equivalent (ADR-0049 §2.3): neither
# activates absolute job closure. A non-empty array is the declaration
# switch; --require-declared-jobs forces closure even when the field is
# absent/empty (fixture / required-declared mode).
HAS_DECL_JOBS="$(printf '%s' "$STRIPPED" | jq -r 'has("trustedWriterJobs")' 2>/dev/null)" || {
  echo "verify_trusted_writer_set: cannot inspect trustedWriterJobs in $SET_FILE (configuration error — fail closed)" >&2
  exit 2
}
DECL_JOBS=""
DECL_JOB_COUNT=0
if [ "$HAS_DECL_JOBS" = "true" ]; then
  DECL_JOBS="$(printf '%s' "$STRIPPED" | jq -r '
      if (.trustedWriterJobs | type) == "array"
         and all(.trustedWriterJobs[]; type == "string")
      then .trustedWriterJobs[]
      else error("trustedWriterJobs must be an array of strings") end
    ' 2>/dev/null)" || {
    echo "verify_trusted_writer_set: malformed trustedWriterJobs in $SET_FILE (configuration error — fail closed)" >&2
    exit 2
  }
  while IFS= read -r JOB_ID; do
    [ -n "$JOB_ID" ] || continue
    case "$JOB_ID" in
      .github/workflows/*.yml#?*) : ;;
      *)
        echo "verify_trusted_writer_set: malformed trustedWriterJobs entry '$JOB_ID' in $SET_FILE (configuration error)" >&2
        exit 2
        ;;
    esac
    DECL_JOB_COUNT=$((DECL_JOB_COUNT + 1))
  done <<EOF
$DECL_JOBS
EOF
fi

ENFORCE_DECLARED_JOBS=0
if [ "$DECL_JOB_COUNT" -gt 0 ] || [ "$REQUIRE_DECLARED_JOBS" -eq 1 ]; then
  ENFORCE_DECLARED_JOBS=1
fi

# ── 2. Observed set — every .github/workflows/*.yml whose top-level
# permissions block declares `contents: write`. The workflow file NAME must
# match the declared trusted writer path (`.github/workflows/<name>.yml`);
# the blob sha is git-resolved at HEAD (never a worktree file).
OBSERVED=""
while IFS= read -r WF; do
  # Minimal permissions-block scan: only the top-level permissions block
  # counts. awk collects between the first `permissions:` (column 0) and the
  # next column-0 key; a `contents: write` line inside marks the writer.
  if awk '
      /^permissions:/ { in_perms=1; next }
      in_perms && /^[a-zA-Z0-9_-]+:/ { in_perms=0 }
      in_perms && /^[[:space:]]+contents:[[:space:]]+write([[:space:]]*#.*)?$/ { found=1 }
      END { exit !found }
    ' "$WF"; then
    WF_NAME="$(basename "$WF")"
    OBSERVED="$OBSERVED $WF_NAME"
  fi
done < <(find .github/workflows -maxdepth 1 -name '*.yml' -type f | sort)

OBSERVED="${OBSERVED# }"

# ── 2b. Observed job-level writers — explicit `jobs.<id>.permissions` blocks
# granting `contents: write` (the DEBT#557 defect: the original scan entered
# only a column-0 `permissions:`). A job ID is `<workflow-rel>#<job>`. A job
# that merely inherits the top-level block is NOT counted here: the top-level
# identity check owns that grant.
OBSERVED_JOBS=""
while IFS= read -r WF; do
  WF_REL=".github/workflows/$(basename "$WF")"
  JOB_LIST="$(awk '
      BEGIN { injobs = 0; job = ""; inperm = 0 }
      function emit() { if (job != "") { print job; job = "" } }
      {
        if (!injobs && $0 ~ /^jobs:[[:space:]]*(#.*)?$/) { injobs = 1; next }
        if (!injobs) next
        if ($0 ~ /^[^[:space:]#]/) { injobs = 0; inperm = 0; job = ""; next }
        if ($0 ~ /^  [A-Za-z0-9_.-]+:[[:space:]]*(#.*)?$/) {
          name = $0
          sub(/^  /, "", name)
          sub(/:[[:space:]]*(#.*)?$/, "", name)
          job = name
          inperm = 0
          next
        }
        if ($0 ~ /^    permissions:[[:space:]]*(#.*)?$/) { inperm = 1; next }
        if ($0 ~ /^    permissions:[[:space:]]+write-all([[:space:]]|$)/) { emit(); inperm = 0; next }
        if ($0 ~ /^    permissions:[[:space:]]*\{.*contents:[[:space:]]*write/) { emit(); inperm = 0; next }
        if (inperm) {
          if ($0 ~ /^      contents:[[:space:]]+write([[:space:]]|$)/) { emit(); inperm = 0; next }
          if ($0 ~ /^[[:space:]]*[A-Za-z0-9_-]+:/ && $0 !~ /^      /) { inperm = 0 }
          next
        }
      }
    ' "$WF")" || true
  while IFS= read -r JOB_NAME; do
    [ -n "$JOB_NAME" ] || continue
    OBSERVED_JOBS="${OBSERVED_JOBS}${WF_REL}#${JOB_NAME}
"
  done <<EOF
$JOB_LIST
EOF
done < <(find .github/workflows -maxdepth 1 -name '*.yml' -type f | sort)

OBSERVED_JOBS="$(printf '%s' "$OBSERVED_JOBS" | sed '/^$/d' | sort -u)"
OBSERVED_JOB_COUNT=0
if [ -n "$OBSERVED_JOBS" ]; then
  OBSERVED_JOB_COUNT="$(printf '%s\n' "$OBSERVED_JOBS" | grep -c . || true)"
fi

if [ -n "$EXPECT_COUNT" ]; then
  [[ "$EXPECT_COUNT" =~ ^[0-9]+$ ]] || {
    echo "verify_trusted_writer_set: --expect '$EXPECT_COUNT' is not a count" >&2
    exit 2
  }
  OBS_COUNT="$(printf '%s\n' "$OBSERVED" | grep -c . || true)"
  if [ "$OBS_COUNT" != "$EXPECT_COUNT" ]; then
    echo "verify_trusted_writer_set: expected $EXPECT_COUNT contents:write workflow(s), observed $OBS_COUNT:${OBSERVED:+ $OBSERVED}" >&2
    exit 2
  fi
fi

# ── 3. Exact equality check (⊆ ∧ ⊇) — TWO identities (plan v12, OQ4):
#   a) WRITER identity: the observed top-level contents:write holder must be
#      EXACTLY the declared trustedWriterWorkflow (single writer — the gate's
#      top-level scan is what the authoritative design relies on; job-level
#      write holders such as canonical-main accept are transport-only and
#      never count here, ADR-0022 §4).
#   b) ADMISSION identity: the declared trustedAdmissionWorkflowSha is the
#      blob sha of the ADMISSION workflow the single writer trusts
#      (admission-check.yml). Its HEAD blob must equal the declaration
#      (HEAD blob vs 선언 — 기존 방식 유지).
# A violation in either direction fails (fail-closed).
MISMATCH=0
if [ -n "$OBSERVED" ]; then
  for WF_NAME in $OBSERVED; do
    WF_REL=".github/workflows/$WF_NAME"
    if [ "$WF_REL" != "$DECL_WF" ]; then
      echo "verify_trusted_writer_set: VIOLATION — $WF_REL holds contents:write but is NOT the declared trusted writer $DECL_WF (ADR-0022 §4, single writer)" >&2
      MISMATCH=1
    else
      echo "verify_trusted_writer_set: OK — $WF_REL is the declared trusted writer"
    fi
  done
else
  echo "verify_trusted_writer_set: VIOLATION — no workflow holds contents:write but TrustedWriterSet declares writer $DECL_WF (exact equality broken)" >&2
  MISMATCH=1
fi

# ── 3b. Admission identity — the declared admission file's HEAD blob must
# equal trustedAdmissionWorkflowSha (기존 방식 유지: HEAD blob vs 선언).
# GHEC: admission_producer.yml (deleted in CI=0) → admission-check.yml.
ADMISSION_FILE=".github/workflows/admission-check.yml"
ADM_BLOB="$(git rev-parse "HEAD:$ADMISSION_FILE" 2>/dev/null || true)"
if [ "$DECL_SHA" != "$ADM_BLOB" ]; then
  echo "verify_trusted_writer_set: VIOLATION — $ADMISSION_FILE HEAD blob ${ADM_BLOB:-<missing>} != declared trustedAdmissionWorkflowSha $DECL_SHA (single-value, atomic update required)" >&2
  MISMATCH=1
else
  echo "verify_trusted_writer_set: OK — $ADMISSION_FILE@$ADM_BLOB == trustedAdmissionWorkflowSha"
fi

# Exact equality also requires the declared member to be OBSERVED (⊇).
BLOB_OBS=0
if [ -n "$OBSERVED" ] && printf '%s\n' "$OBSERVED" | grep -qxF "$(basename "$DECL_WF")"; then
  BLOB_OBS=1
fi
if [ "$BLOB_OBS" -ne 1 ]; then
  echo "verify_trusted_writer_set: VIOLATION — declared trusted writer $DECL_WF not observed with contents:write (exact equality broken)" >&2
  MISMATCH=1
fi

# ── 3c. Job-level absolute closure (ADR-0049 R3 semantics: ⊆ ∧ ⊇). Active
# only when the declaration names jobs (human rotation switch) or when
# --require-declared-jobs forces it (fixture mode); otherwise report a note so
# the live tree stays green while the named-set decision is pending.
if [ "$ENFORCE_DECLARED_JOBS" -eq 1 ]; then
  JOB_CLOSURE_OK=1
  if [ -n "$OBSERVED_JOBS" ]; then
    while IFS= read -r JOB_ID; do
      [ -n "$JOB_ID" ] || continue
      if ! has_line "$DECL_JOBS" "$JOB_ID"; then
        echo "verify_trusted_writer_set: VIOLATION — tws_job_not_declared:$JOB_ID (job-level contents:write holder is not in trustedWriterJobs)" >&2
        MISMATCH=1
        JOB_CLOSURE_OK=0
      fi
    done <<EOF
$OBSERVED_JOBS
EOF
  fi
  if [ -n "$DECL_JOBS" ]; then
    while IFS= read -r JOB_ID; do
      [ -n "$JOB_ID" ] || continue
      if ! has_line "$OBSERVED_JOBS" "$JOB_ID"; then
        echo "verify_trusted_writer_set: VIOLATION — tws_declared_job_not_observed:$JOB_ID (trustedWriterJobs entry has no job-level contents:write grant)" >&2
        MISMATCH=1
        JOB_CLOSURE_OK=0
      fi
    done <<EOF
$DECL_JOBS
EOF
  fi
  if [ "$JOB_CLOSURE_OK" -eq 1 ]; then
    echo "verify_trusted_writer_set: OK — job-level contents:write holders == trustedWriterJobs ($OBSERVED_JOB_COUNT observed, $DECL_JOB_COUNT declared)"
  fi
elif [ "$OBSERVED_JOB_COUNT" -gt 0 ]; then
  echo "verify_trusted_writer_set: NOTE — job-level contents:write holders observed without a declared trustedWriterJobs set ($OBSERVED_JOB_COUNT; absolute closure requires trustedWriterJobs; --require-declared-jobs enables fixture mode)"
  printf '%s\n' "$OBSERVED_JOBS" | sed 's/^/  /'
fi


# ── 3d. Toolchain pin atomicity (#1185) — the cache publisher's
# `TOOLCHAIN_PIN` and every actual `setup-axiom-toolchain` `uses:` ref must
# point at the same action tree as the candidate, and the pinned commit must
# carry the same action tree as the PR/merge-group base.
#
# Bounded same-PR rotation (2026-12-15): a PR that changes the action body
# MUST rotate the pin, but the old rule also required the pin commit to be in
# the base, which no same-PR rotation can satisfy — an action change was
# structurally unlandable (unverified deadlock from 320d6f62). The base rule
# is narrowed, not removed: if the pin tree differs from the base tree, it is
# accepted only when the pin commit's PARENT carries the base action tree, so
# the action delta is exactly the pin commit. Steady state (pin in base) is
# unchanged and everything else stays fail-closed.
#
# Scope: ci-cache-publisher.yml only. admission-gate-v2.yml invokes the action
# with provision-scope:nim; its Lean/elan body is not executed there, so its
# older pin is intentionally outside this atomicity contract (derived from the
# step's provision scope, not a hard-coded path allowlist).
TOOLCHAIN_WORKFLOW=".github/workflows/ci-cache-publisher.yml"
TOOLCHAIN_ACTION_DIR=".github/actions/setup-axiom-toolchain"
PIN_FAIL=0
CACHE_WF_BODY="$(git show "HEAD:$TOOLCHAIN_WORKFLOW" 2>/dev/null || true)"
if [ -z "$CACHE_WF_BODY" ]; then
  echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_workflow_missing:$TOOLCHAIN_WORKFLOW (fail closed)" >&2
  PIN_FAIL=1
else
  PIN_LINES="$(printf '%s\n' "$CACHE_WF_BODY" | grep -E '^[[:space:]]*TOOLCHAIN_PIN:[[:space:]]*' || true)"
  PIN_COUNT="$(printf '%s\n' "$PIN_LINES" | grep -c . || true)"
  if [ "$PIN_COUNT" -ne 1 ]; then
    echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_line_count:$PIN_COUNT (expected 1, fail closed)" >&2
    PIN_FAIL=1
  else
    TOOLCHAIN_PIN="$(printf '%s\n' "$PIN_LINES" | sed -E 's/^[[:space:]]*TOOLCHAIN_PIN:[[:space:]]*//; s/[[:space:]]+#.*$//' | tr -d '"' | tr -d "'" | tr -d '[:space:]')"
    if ! is_oid "$TOOLCHAIN_PIN"; then
      echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_malformed:${TOOLCHAIN_PIN:-<empty>}" >&2
      PIN_FAIL=1
    else
      USES_ALL="$(printf '%s\n' "$CACHE_WF_BODY" | grep -E '^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]+.*setup-axiom-toolchain@' || true)"
      USES_COUNT="$(printf '%s\n' "$USES_ALL" | grep -c . || true)"
      USES_VALID="$(printf '%s\n' "$USES_ALL" | grep -E '^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]+.*setup-axiom-toolchain@[0-9a-f]{40}([[:space:]]|$)' || true)"
      USES_VALID_COUNT="$(printf '%s\n' "$USES_VALID" | grep -c . || true)"
      if [ "$USES_COUNT" -eq 0 ] || [ "$USES_COUNT" -ne "$USES_VALID_COUNT" ]; then
        echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_uses_ref_malformed:$USES_COUNT/$USES_VALID_COUNT (fail closed)" >&2
        PIN_FAIL=1
      else
        USES_REFS="$(printf '%s\n' "$USES_VALID" | sed -E 's/.*setup-axiom-toolchain@([0-9a-f]{40}).*/\1/' | sort -u)"
        USES_REF_COUNT="$(printf '%s\n' "$USES_REFS" | grep -c . || true)"
        USES_REFS_FLAT="$(printf '%s\n' "$USES_REFS" | tr '\n' ',')"
        USES_REFS_FLAT="${USES_REFS_FLAT%,}"
        if [ "$USES_REF_COUNT" -ne 1 ] || [ "$USES_REFS" != "$TOOLCHAIN_PIN" ]; then
          echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_uses_ref_mismatch:${USES_REFS_FLAT:-<none>} != $TOOLCHAIN_PIN (fail closed)" >&2
          PIN_FAIL=1
        fi
      fi
      if ! git cat-file -e "${TOOLCHAIN_PIN}^{commit}" 2>/dev/null; then
        echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_commit_unreadable:$TOOLCHAIN_PIN (fetch the pin before this gate, fail closed)" >&2
        PIN_FAIL=1
      else
        PIN_TREE="$(git rev-parse "$TOOLCHAIN_PIN:$TOOLCHAIN_ACTION_DIR" 2>/dev/null || true)"
        HEAD_TREE="$(git rev-parse "HEAD:$TOOLCHAIN_ACTION_DIR" 2>/dev/null || true)"
        if [ -z "$PIN_TREE" ] || [ -z "$HEAD_TREE" ]; then
          echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_action_tree_missing (pin=${PIN_TREE:-<none>} head=${HEAD_TREE:-<none>}, fail closed)" >&2
          PIN_FAIL=1
        elif [ "$PIN_TREE" != "$HEAD_TREE" ]; then
          echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_action_tree_mismatch:pin=$PIN_TREE head=$HEAD_TREE (rotate the pin with the action body)" >&2
          PIN_FAIL=1
        fi
        if [ -d .tws-base ]; then
          BASE_TREE="$(git -C .tws-base rev-parse "HEAD:$TOOLCHAIN_ACTION_DIR" 2>/dev/null || true)"
          if [ -z "$BASE_TREE" ]; then
            echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_base_tree_unreadable (fail closed)" >&2
            PIN_FAIL=1
          elif [ "$PIN_TREE" != "$BASE_TREE" ]; then
            # Bounded same-PR rotation: a pin commit that is not yet in the
            # base is accepted only when the pin commit's PARENT carries the
            # same action tree as the base. That bounds the action-body delta
            # to exactly one commit: the candidate body (already equal to the
            # pin body by the atomicity check above) was introduced on top of
            # the base body, so the pin cannot point at divergent bytes, and a
            # multi-commit action rewrite cannot be smuggled in by pinning the
            # last commit. The steady state (pin already in base) is unchanged;
            # every other case stays fail-closed. The pin commit is fetched
            # with its parent (depth 2) by the hosting workflow.
            PIN_PARENT_TREE="$(git rev-parse "${TOOLCHAIN_PIN}^:${TOOLCHAIN_ACTION_DIR}" 2>/dev/null || true)"
            if [ -n "$PIN_PARENT_TREE" ] && [ "$PIN_PARENT_TREE" = "$BASE_TREE" ]; then
              echo "verify_trusted_writer_set: NOTE — toolchain pin $TOOLCHAIN_PIN is a bounded same-PR rotation (pin commit parent action tree == base action tree)"
            else
              echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_not_in_base:pin=$PIN_TREE base=$BASE_TREE parent=${PIN_PARENT_TREE:-<unreadable>} (a PR cannot self-pin; a bounded rotation requires the pin commit parent action tree to equal the base action tree)" >&2
              PIN_FAIL=1
            fi
          fi
        elif [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ] || [ "${GITHUB_EVENT_NAME:-}" = "merge_group" ]; then
          echo "verify_trusted_writer_set: VIOLATION — toolchain_pin_base_missing (PR/merge_group requires .tws-base, fail closed)" >&2
          PIN_FAIL=1
        fi
      fi
    fi
  fi
fi
if [ "$PIN_FAIL" -eq 0 ]; then
  echo "verify_trusted_writer_set: OK — toolchain pin $TOOLCHAIN_PIN is atomic with $TOOLCHAIN_ACTION_DIR"
else
  echo "verify_trusted_writer_set: FAIL (toolchain pin atomicity violated — fail closed)" >&2
  exit 1
fi

if [ "$MISMATCH" -ne 0 ]; then
  echo "verify_trusted_writer_set: FAIL (exact TrustedWriterSet equality violated — fail closed)" >&2
  exit 1
fi
echo "verify_trusted_writer_set: PASS — contents:write holders == TrustedWriterSet = { $DECL_WF@$DECL_SHA }"