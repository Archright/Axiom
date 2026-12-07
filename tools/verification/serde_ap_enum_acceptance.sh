#!/usr/bin/env bash
# Acceptance for the serde_json arbitrary_precision / untagged-enum
# external-replay claim.
#
# Two terminal axes are deliberately separated:
#   - externalClaimAccepted: claim/state/report agree and the dry-run is READY
#   - formalVerificationComplete: runOutcome.verificationComplete from the state
#
# A lane result of `unknown` is NOT completion. This script requires the exact
# expected out-of-subset grammar unknown, zero error/timeout, enumerated
# coverage, the expected claim/state/report set, and byte-identical reruns.
#
# Usage:
#   tools/verification/serde_ap_enum_acceptance.sh \
#     --subject /tmp/serde_determinism_audit/subject \
#     [--work /tmp/serde_ap_enum_accept] \
#     [--lock experiments/.../locks/verification_scope.ap_enum.arbitrary_precision.lock] \
#     [--pinned-lock experiments/.../inputs/ap_enum.Cargo.lock] \
#     [--preflight <repo>/bin/serde_isf64_preflight]
#
# Requires: bash, git, jq, python3, cargo, charon, sha256sum, and the executable
# preflight. No network writes and no upstream writes.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

SUBJECT=""
WORK="${WORK:-/tmp/serde_ap_enum_accept}"
LOCK="${REPO_ROOT}/experiments/serde-json-contradiction-2026-12/locks/verification_scope.ap_enum.arbitrary_precision.lock"
PINNED_LOCK="${REPO_ROOT}/experiments/serde-json-contradiction-2026-12/inputs/ap_enum.Cargo.lock"
AX_BIN="${REPO_ROOT}/bin/ax"
CLAIM_BIN="${REPO_ROOT}/bin/serde_ap_enum_replay_claim"
PREFLIGHT="${REPO_ROOT}/bin/serde_isf64_preflight"
TARGET="serde_json::de::ParserNumber::visit"
SPEC_ID="SPEC-SERDE-AP-ENUM"
SPEC_REL="config/claims/serde_ap_enum_ap.json"
SPEC_IDENTITY="5504d425fcb85551c4cdeabe52de4cf5d7c882fb2b094de1b17a02382f2af536"
COMMIT="f51fa15a7015c7d02817a46d2db44c899a0016e8"
TREE="a428bd2128316e398abdf3eec298a208833adf3c"
MODULE="src/de.rs"
MODULE_SHA="cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5"
SUBJECT_LOCK_SHA="192c7e551ae720b9aea72611d53f37006b0ff38bc54652dd9af13fc5b6cce5a7"
PINNED_LOCK_SHA="c4dc682cd3bdb3dd0112ab5e970cfb74a0c5ac22022b4e6465eef988bf2e74a4"
EXPECTED_UNKNOWN="1"
EXPECTED_ERROR="0"
# Canonical `ax prove` projects runOutcome.verdict=FAIL to exit 1 when the
# pinned AP body is out of grammar. Exit 1 is not completion; 2/3 are I/O or
# target-resolution failures. The state and report assertions are the gate.
EXPECTED_LANE_EXIT="1"

die() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
note() { printf '%s\n' "$*"; }
usage() { sed -n '12,23p' "${BASH_SOURCE[0]}"; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --subject) SUBJECT="$2"; shift 2 ;;
        --work) WORK="$2"; shift 2 ;;
        --lock) LOCK="$2"; shift 2 ;;
        --pinned-lock) PINNED_LOCK="$2"; shift 2 ;;
        --ax) AX_BIN="$2"; shift 2 ;;
        --claim-bin) CLAIM_BIN="$2"; shift 2 ;;
        --preflight) PREFLIGHT="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done
[[ -n "$SUBJECT" ]] || die "--subject is required"
[[ -d "$SUBJECT" ]] || die "subject directory not found: $SUBJECT"
[[ -f "$LOCK" ]] || die "scope lock not found: $LOCK"
[[ -f "$PINNED_LOCK" ]] || die "pinned probe lock not found: $PINNED_LOCK"
[[ -x "$AX_BIN" ]] || die "ax binary not executable: $AX_BIN"
[[ -x "$CLAIM_BIN" ]] || die "claim producer not executable: $CLAIM_BIN"
[[ -x "$PREFLIGHT" ]] || die "preflight not executable: $PREFLIGHT"

require_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"; }
require_cmd git
require_cmd jq
require_cmd python3
require_cmd cargo
require_cmd charon
require_cmd sha256sum
require_cmd gh

if ! gh auth status >/dev/null 2>&1; then
    die "gh native auth required (put an authenticated native gh on PATH)"
fi

mkdir -p "$WORK"
CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}"
export CARGO_NET_OFFLINE=true
export AXIOM_ROOT="$REPO_ROOT"
export AXIOM_CHARON_BIN="$(command -v charon)"

assert_preflight() {
    local state="$1"
    local log="$2"
    local lock="$state/data/verification_scope.lock"
    [[ -f "$lock" ]] || die "preflight scope lock missing: $lock"
    set +e
    "$PREFLIGHT" --subject "$SUBJECT" --state-root "$state" --lock "$lock" \
        --module "$MODULE" --module-sha256 "$MODULE_SHA" \
        --charon "$(command -v charon)" \
        --cargo-home "${CARGO_HOME:-$HOME/.cargo}" --json >"$log" 2>&1
    local code=$?
    set -e
    if [[ "$code" -ne 0 ]]; then
        cat "$log" >&2
        die "preflight exited $code (expected PASS): $log"
    fi
    if ! jq -e '.status == "PASS"' "$log" >/dev/null 2>&1; then
        cat "$log" >&2
        die "preflight status is not PASS (or JSON unparsable): $log"
    fi
    note "[preflight] PASS ($log)"
}

PREFLIGHT_STATE="$WORK/preflight_state"
rm -rf "$PREFLIGHT_STATE"
mkdir -p "$PREFLIGHT_STATE/data"
cp "$LOCK" "$PREFLIGHT_STATE/data/verification_scope.lock"
assert_preflight "$PREFLIGHT_STATE" "$WORK/preflight.json"

note "[precheck] subject pin and cleanliness"
[[ "$(git -C "$SUBJECT" rev-parse HEAD)" == "$COMMIT" ]] \
    || die "subject commit mismatch"
[[ "$(git -C "$SUBJECT" rev-parse 'HEAD^{tree}')" == "$TREE" ]] \
    || die "subject tree mismatch"
[[ "$(sha256sum "$SUBJECT/$MODULE" | awk '{print $1}')" == "$MODULE_SHA" ]] \
    || die "subject module sha256 mismatch"
[[ -z "$(git -C "$SUBJECT" status --porcelain)" ]] \
    || die "subject is dirty before the run"
[[ "$(sha256sum "$SUBJECT/Cargo.lock" | awk '{print $1}')" == "$SUBJECT_LOCK_SHA" ]] \
    || die "subject Cargo.lock mismatch (prepared host premise violated)"
[[ "$(sha256sum "$PINNED_LOCK" | awk '{print $1}')" == "$PINNED_LOCK_SHA" ]] \
    || die "pinned probe Cargo.lock mismatch"

note "[precheck] offline cargo cache (trybuild/toml/indexmap)"
if ! ( cd "$SUBJECT" && cargo fetch --offline --locked ) >"$WORK/precheck.cargo.log" 2>&1; then
    cat "$WORK/precheck.cargo.log" >&2
    die "cargo fetch --offline --locked failed (cache miss; prime the prepared host)"
fi
python3 - "$SUBJECT/Cargo.lock" <<'PY'
import re
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8")
packages = {}
for block in text.split("[[package]]")[1:]:
    name = re.search(r'^name = "([^"]+)"', block, re.M)
    version = re.search(r'^version = "([^"]+)"', block, re.M)
    if name and version:
        packages[name.group(1)] = version.group(1)
for required in ("trybuild", "toml", "indexmap"):
    if required not in packages:
        raise SystemExit(f"CACHE_MISS: {required} not in Cargo.lock")
if not packages["trybuild"].startswith("1.0.126"):
    raise SystemExit(f"CACHE_MISS: trybuild is {packages['trybuild']}, expected 1.0.126")
print("CACHE_PREP_PACKAGES", {k: packages[k] for k in ("trybuild", "toml", "indexmap")})
PY
[[ -z "$(git -C "$SUBJECT" status --porcelain)" ]] \
    || die "subject became dirty during the cache precheck"

assert_claim() {
    local path="$1"
    jq -e \
        --arg target "$TARGET" \
        --arg spec "$SPEC_IDENTITY" \
        --arg commit "$COMMIT" \
        --arg tree "$TREE" \
        --arg module "$MODULE_SHA" \
        '
        .schema == "axiom.external-replay-claim.v1" and
        .claim.outcome == "clDisproved" and
        .claim.solverEvidence == false and
        .claim.replayability == true and
        .projection.specificationId == $spec and
        .projection.subjectId == $target and
        .subject.commit == $commit and
        .subject.tree == $tree and
        .subject.moduleSha256 == $module and
        .observation.rust_value == "E::F(159.1f32)" and
        .observation.serialized_json == "159.1" and
        .observation.direct_f32_roundtrip == true and
        .observation.untagged_roundtrip == false and
        .observation.tagged_roundtrip == false and
        .observation.expected == true and
        .observation.observed == false and
        (.observation.untagged_error | length) > 0 and
        (.observation.tagged_error | length) > 0 and
        (.observation.character | length) > 0 and
        (.observation.targetNote | length) > 0
        ' "$path" >/dev/null || die "claim assertion failed: $path"
}

assert_lane() {
    local run="$1"
    jq -c 'select(.detail == "rust subject lane completed")' \
        "$run/state/logs/ax_prove_trajectory.jsonl" | tail -1 > "$run/lane.json"
    [[ -s "$run/lane.json" ]] || die "lane completion record missing: $run"
    jq -e --arg target "$TARGET" '
        .extra.charon.ok == true and
        (.extra.targets | length) == 1 and
        .extra.targets[0].name == $target and
        .extra.targets[0].status == "unknown" and
        ((.extra.targets[0].reason | startswith("out-of-subset grammar (fail-closed): ")) and
         (.extra.targets[0].reason | contains("outside the closed v1 grammar"))) and
        .extra.summary.failedCount == 0 and
        .extra.summary.timeoutCount == 0 and
        .extra.summary.statusCounts.verified == 0 and
        .extra.summary.statusCounts.failed == 0 and
        .extra.summary.statusCounts.unknown == 1 and
        .extra.summary.statusCounts.error == 0 and
        .extra.coverage.enumerated == true and
        .extra.coverage.addressable >= 1 and
        .extra.coverage.total >= 1 and
        .extra.coverage.unknown == 1 and
        .extra.coverage.error == 0
        ' "$run/lane.json" >/dev/null || die "lane is not the expected out-of-subset unknown: $run"
}

assert_state() {
    local run="$1"
    local state="$run/state/logs/ax_proof_state.json"
    jq -e \
        --arg target "$TARGET" \
        --arg spec "$SPEC_ID" \
        --arg rel "$SPEC_REL" \
        --arg commit "$COMMIT" \
        --arg module "$MODULE_SHA" \
        '
        .schemaVersion == "axiom.report.v1" and
        .display.schemaVersion == "bug-verdict-display-v3" and
        (.display.units | length) == 1 and
        .display.units[0].targetSymbol == $target and
        .display.units[0].adoptedSpecRef.specId == $spec and
        .display.units[0].adoptedSpecRef.specRelPath == $rel and
        .display.units[0].propositionVerdict == "DISPROVED" and
        .display.units[0].bugAttribution == "BUG_SUSPECTED" and
        .display.units[0].requirementSourceStatus == "recordedDisclaiming" and
        .runOutcome.executionComplete == true and
        .runOutcome.verificationComplete == false and
        .runOutcome.verdict == "FAIL" and
        .findingEvidence[$target].claimOutcome == "clDisproved" and
        .findingEvidence[$target].rowStatus == "failed" and
        .findingEvidence[$target].machineVerdict == "FAIL" and
        .findingEvidence[$target].machineEstablished == true and
        (.findingEvidence[$target].counterExample | length) == 10 and
        (.findingEvidence[$target].quartetPayloadDigest | test("^[0-9a-f]{64}$")) and
        .findingEvidence[$target].subjectCommit == $commit and
        .findingEvidence[$target].subjectBlob == $module and
        (.findingEvidence[$target].counterExample | index("input.rust_value=E::F(159.1f32)")) != null and
        (.findingEvidence[$target].counterExample | index("replay.verdict=rvAgree")) != null and
        ([.findingEvidence[$target].counterExample[] | select(contains("tests/test.rs:593-601"))] | length) > 0
        ' "$state" >/dev/null || die "state assertion failed: $run"
}

assert_report() {
    local run="$1"
    jq -e --arg target "$TARGET" '
        .schemaVersion == "upstream-report-cli-result-v2" and
        .dryRun == true and
        (.results | length) == 1 and
        .results[0].targetSymbol == $target and
        .results[0].status == "READY" and
        .results[0].blockedReason == "" and
        .results[0].issue == null and
        .results[0].requestedRepository == "serde-rs/json" and
        .results[0].resolvedRepository == "serde-rs/json" and
        (.results[0].findingKey | test("^[0-9a-f]{64}$"))
        ' "$run/report.json" >/dev/null || die "report assertion failed: $run"
}

UPSTREAM_BEFORE="$(find "$REPO_ROOT/data/upstream_reports" -type f 2>/dev/null | wc -l | tr -d ' ')"

for X in a b; do
    RUN="$WORK/run_$X"
    STATE="$RUN/state"
    SCRATCH="$RUN/scratch"
    rm -rf "$RUN"
    mkdir -p "$STATE/data" "$STATE/claims" "$SCRATCH"
    cp "$LOCK" "$STATE/data/verification_scope.lock"

    note "[run $X] preflight"
    assert_preflight "$STATE" "$RUN/preflight.json"

    note "[run $X] claim producer"
    if ! "$CLAIM_BIN" --subject "$SUBJECT" --state-root "$STATE" --scratch "$SCRATCH" \
        --pinned-lock "$PINNED_LOCK" \
        --out "$STATE/claims/serde_ap_enum_replay_claim.json" >"$RUN/claim.log" 2>&1; then
        cat "$RUN/claim.log" >&2
        die "claim producer failed (run $X)"
    fi
    assert_claim "$STATE/claims/serde_ap_enum_replay_claim.json"

    note "[run $X] ax prove"
    set +e
    AXIOM_STATE_DIR="$STATE" "$AX_BIN" prove --project "$SUBJECT" --target "$TARGET" \
        >"$RUN/prove.log" 2>&1
    LANE_EXIT=$?
    set -e
    printf '%s\n' "$LANE_EXIT" > "$RUN/lane.exit"
    if [[ "$LANE_EXIT" != "$EXPECTED_LANE_EXIT" ]]; then
        tail -80 "$RUN/prove.log" >&2
        die "unexpected ax prove exit $LANE_EXIT (run $X)"
    fi
    assert_lane "$RUN"
    assert_state "$RUN"

    note "[run $X] upstream dry-run"
    if ! ( cd "$REPO_ROOT" && "$AX_BIN" report --upstream --dry-run --json \
        --state-file "$STATE/logs/ax_proof_state.json" ) >"$RUN/report.json" 2>"$RUN/report.err"; then
        cat "$RUN/report.err" >&2
        die "upstream dry-run failed (run $X)"
    fi
    assert_report "$RUN"

    ( cd "$REPO_ROOT" && "$AX_BIN" report --canonical-digest \
        --state-file "$STATE/logs/ax_proof_state.json" ) >"$RUN/canonical.txt" 2>"$RUN/canonical.err" \
        || die "canonical digest failed (run $X)"
    grep -Eq '^[0-9a-f]{64}$' "$RUN/canonical.txt" \
        || die "canonical digest is not a 64-hex line (run $X)"

    [[ -z "$(git -C "$SUBJECT" status --porcelain)" ]] \
        || die "subject became dirty during run $X"

    sha256sum "$STATE/logs/ax_proof_state.json" | awk '{print $1}' > "$RUN/state.sha256"
    sha256sum "$STATE/claims/serde_ap_enum_replay_claim.json" | awk '{print $1}' > "$RUN/claim.sha256"
    sha256sum "$RUN/report.json" | awk '{print $1}' > "$RUN/report.sha256"
    jq -S '{charon: .extra.charon, targets: .extra.targets, summary: .extra.summary, coverage: .extra.coverage, identityBundleDigest: .extra.identityBundleDigest}' \
        "$RUN/lane.json" > "$RUN/lane.canon.json"
done

note "[compare] byte-identical conservative reruns"
cmp "$WORK/run_a/state/claims/serde_ap_enum_replay_claim.json" \
    "$WORK/run_b/state/claims/serde_ap_enum_replay_claim.json" \
    || die "claim bytes differ between runs"
cmp "$WORK/run_a/state/logs/ax_proof_state.json" \
    "$WORK/run_b/state/logs/ax_proof_state.json" \
    || die "state bytes differ between runs"
cmp "$WORK/run_a/report.json" "$WORK/run_b/report.json" \
    || die "report bytes differ between runs"
cmp "$WORK/run_a/canonical.txt" "$WORK/run_b/canonical.txt" \
    || die "canonical digest differs between runs"
cmp "$WORK/run_a/lane.canon.json" "$WORK/run_b/lane.canon.json" \
    || die "lane summary differs between runs"

UPSTREAM_AFTER="$(find "$REPO_ROOT/data/upstream_reports" -type f 2>/dev/null | wc -l | tr -d ' ')"
[[ "$UPSTREAM_BEFORE" == "$UPSTREAM_AFTER" ]] \
    || die "upstream report ledger changed (writes are forbidden in dry-run)"
[[ -z "$(git -C "$SUBJECT" status --porcelain)" ]] \
    || die "subject dirty after all runs"

CLAIM_SHA="$(cat "$WORK/run_a/claim.sha256")"
STATE_SHA="$(cat "$WORK/run_a/state.sha256")"
REPORT_SHA="$(cat "$WORK/run_a/report.sha256")"
CANON="$(tr -d '\n' < "$WORK/run_a/canonical.txt")"
REPORT_STATUS="$(jq -r '.results[0].status' "$WORK/run_a/report.json")"

cat <<EOF
PASS: serde_json AP enum external replay claim acceptance
  subject=$SUBJECT
  target=$TARGET
  claim_outcome=clDisproved
  requirement_source_status=recordedDisclaiming
  bug_attribution=BUG_SUSPECTED
  proposition_verdict=DISPROVED
  lane_exit=$EXPECTED_LANE_EXIT
  lane_charon_ok=true
  lane_unknown=$EXPECTED_UNKNOWN
  lane_error=$EXPECTED_ERROR
  formal_verification_complete=false
  external_claim_accepted=true
  report_status=$REPORT_STATUS
  claim_sha256=$CLAIM_SHA
  state_sha256=$STATE_SHA
  report_sha256=$REPORT_SHA
  canonical_digest=$CANON
  subject_clean=true
  upstream_writes=0
EOF