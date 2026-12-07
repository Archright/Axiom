#!/usr/bin/env bash
# Formal-witness lane runner for the serde_json arbitrary_precision /
# untagged-enum exact witness E::F(159.1f32).
#
# Contract: docs/spec/formal_witness_lane_contract.md
#
# Terminal vocabulary:
#   FORMAL_REFUTED  -> exit 0 (maps to BUG_SUSPECTED; no attribution change)
#   INCONSISTENT    -> exit 1 (escalation; never "no contradiction")
#   INFEASIBLE      -> exit 2 (no verdict; never "no contradiction")
#
# This runner never writes to the subject and never changes ax state.
# Tool binaries and caches live outside the repository.
#
# Usage:
#   tools/verification/serde_ap_enum_formal_witness.sh \
#     --subject /tmp/serde_determinism_audit/subject \
#     [--work /tmp/serde_ap_enum_formal_witness] \
#     [--pinned-lock experiments/.../inputs/ap_enum.Cargo.lock] \
#     [--kani-home /tmp/kani_home] \
#     [--kani-install-bin /tmp/kani_install/bin] \
#     [--skip-miri]
#
# Requires: bash, git, jq, python3, cargo, sha256sum, timeout, Kani 0.68.0
# (cargo-kani on PATH or under --kani-install-bin), and the pinned Miri
# toolchain for the cross-check. The Kani bundle must be at
# $KANI_HOME/kani-0.68.0.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

SUBJECT=""
WORK="${WORK:-/tmp/serde_ap_enum_formal_witness}"
PINNED_LOCK="${REPO_ROOT}/experiments/serde-json-contradiction-2026-12/inputs/ap_enum.Cargo.lock"
CLAIM_BIN="${REPO_ROOT}/bin/serde_ap_enum_replay_claim"
KANI_HOME_BASE="${KANI_HOME:-$HOME/.kani}"
KANI_INSTALL_BIN=""
SKIP_MIRI="0"

TARGET="serde_json::de::ParserNumber::visit"
SPEC_ID="SPEC-SERDE-AP-ENUM"
COMMIT="f51fa15a7015c7d02817a46d2db44c899a0016e8"
TREE="a428bd2128316e398abdf3eec298a208833adf3c"
MODULE="src/de.rs"
MODULE_SHA="cb55666913c47d86130e7bd48a9c35081ea9a4bb0e2c45ab6429912d905629c5"
SUBJECT_LOCK_SHA="192c7e551ae720b9aea72611d53f37006b0ff38bc54652dd9af13fc5b6cce5a7"
PINNED_LOCK_SHA="c4dc682cd3bdb3dd0112ab5e970cfb74a0c5ac22022b4e6465eef988bf2e74a4"
PROBE_SOURCE_SHA="9f84e0e707b42f1bc44e7466b07c4f9a23cbdcd2f8685b0f421a8e5facf3a6ef"

KANI_VERSION="0.68.0"
CBMC_VERSION="6.11.0"
KISSAT_VERSION="4.0.1"
KANI_RUSTC="nightly-2026-08-21"
MIRI_TOOLCHAIN="nightly-2026-09-17"
UNWINDS=(8 16 32 64 128 256)
HARNESS="ap_enum_deserialization_fails"
TIMEOUT_SECONDS=3600

die() { printf 'FAIL: %s\n' "$*" >&2; exit 2; }
note() { printf '%s\n' "$*"; }
usage() { sed -n '13,35p' "${BASH_SOURCE[0]}"; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --subject) SUBJECT="$2"; shift 2 ;;
        --work) WORK="$2"; shift 2 ;;
        --pinned-lock) PINNED_LOCK="$2"; shift 2 ;;
        --claim-bin) CLAIM_BIN="$2"; shift 2 ;;
        --kani-home) KANI_HOME_BASE="$2"; shift 2 ;;
        --kani-install-bin) KANI_INSTALL_BIN="$2"; shift 2 ;;
        --skip-miri) SKIP_MIRI="1"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

[[ -n "$SUBJECT" ]] || die "--subject is required"
[[ -d "$SUBJECT" ]] || die "subject directory not found: $SUBJECT"
[[ -f "$PINNED_LOCK" ]] || die "pinned lock not found: $PINNED_LOCK"
[[ -x "$CLAIM_BIN" ]] || die "claim producer not executable: $CLAIM_BIN"

require_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"; }
require_cmd git
require_cmd jq
require_cmd python3
require_cmd cargo
require_cmd sha256sum
require_cmd timeout

if [[ -n "$KANI_INSTALL_BIN" ]]; then
    [[ -x "$KANI_INSTALL_BIN/cargo-kani" ]] \
        || die "cargo-kani not executable under $KANI_INSTALL_BIN"
    export PATH="$KANI_INSTALL_BIN:$PATH"
fi
command -v cargo-kani >/dev/null 2>&1 \
    || die "cargo-kani not found (install kani-verifier $KANI_VERSION outside the repo)"

KANI_BUNDLE="$KANI_HOME_BASE/kani-$KANI_VERSION"
[[ -x "$KANI_BUNDLE/bin/cbmc" ]] || die "Kani bundle missing: $KANI_BUNDLE"
export KANI_HOME="$KANI_HOME_BASE"
export CARGO_NET_OFFLINE=true
export NO_COLOR=1
export TERM=dumb

mkdir -p "$WORK" "$WORK/kani" "$WORK/miri" "$WORK/results"
WORK="$(cd "$WORK" && pwd)"
RESULT="$WORK/results/formal_witness_result.json"
IDENTITY="$WORK/results/tool_identity.json"

note "[precheck] subject pin and cleanliness"
[[ "$(git -C "$SUBJECT" rev-parse HEAD)" == "$COMMIT" ]] \
    || die "subject commit mismatch"
[[ "$(git -C "$SUBJECT" rev-parse 'HEAD^{tree}')" == "$TREE" ]] \
    || die "subject tree mismatch"
[[ "$(sha256sum "$SUBJECT/$MODULE" | awk '{print $1}')" == "$MODULE_SHA" ]] \
    || die "subject module sha256 mismatch"
[[ "$(sha256sum "$SUBJECT/Cargo.lock" | awk '{print $1}')" == "$SUBJECT_LOCK_SHA" ]] \
    || die "subject Cargo.lock mismatch"
[[ "$(sha256sum "$PINNED_LOCK" | awk '{print $1}')" == "$PINNED_LOCK_SHA" ]] \
    || die "pinned probe Cargo.lock mismatch"
[[ -z "$(git -C "$SUBJECT" status --porcelain)" ]] \
    || die "subject is dirty before the run"

note "[precheck] tool identity"
KANI_REPORTED="$(cargo kani --version 2>&1 | sed -n 1p)"
[[ "$KANI_REPORTED" == *"$KANI_VERSION"* ]] \
    || die "cargo kani version mismatch: $KANI_REPORTED"
CBMC_REPORTED="$("$KANI_BUNDLE/bin/cbmc" --version 2>&1 | sed -n 1p)"
[[ "$CBMC_REPORTED" == *"$CBMC_VERSION"* ]] \
    || die "CBMC version mismatch: $CBMC_REPORTED"
KISSAT_REPORTED="$("$KANI_BUNDLE/bin/kissat" --version 2>&1 | sed -n 1p)"
[[ "$KISSAT_REPORTED" == *"$KISSAT_VERSION"* ]] \
    || die "Kissat version mismatch: $KISSAT_REPORTED"
MIRI_REPORTED="$(cargo "+$MIRI_TOOLCHAIN" miri --version 2>&1 | sed -n 1p)"
[[ "$MIRI_REPORTED" == *"miri 0.1.0"* ]] \
    || die "Miri version mismatch: $MIRI_REPORTED"

jq -n \
    --arg kani "$KANI_REPORTED" \
    --arg cbmc "$CBMC_REPORTED" \
    --arg kissat "$KISSAT_REPORTED" \
    --arg kani_rustc "$KANI_RUSTC" \
    --arg miri "$MIRI_REPORTED" \
    --arg miri_toolchain "$MIRI_TOOLCHAIN" \
    --arg kani_compiler_sha "$(sha256sum "$KANI_BUNDLE/bin/kani-compiler" | awk '{print $1}')" \
    --arg kani_driver_sha "$(sha256sum "$KANI_BUNDLE/bin/kani-driver" | awk '{print $1}')" \
    --arg cbmc_sha "$(sha256sum "$KANI_BUNDLE/bin/cbmc" | awk '{print $1}')" \
    --arg kissat_sha "$(sha256sum "$KANI_BUNDLE/bin/kissat" | awk '{print $1}')" \
    --arg cargo_kani_sha "$(sha256sum "$(command -v cargo-kani)" | awk '{print $1}')" \
    --arg kani_home "$KANI_HOME_BASE" \
    '{kani:$kani,cbmc:$cbmc,kissat:$kissat,kani_rustc:$kani_rustc,miri:$miri,
      miri_toolchain:$miri_toolchain,kani_home:$kani_home,
      sha256:{kani_compiler:$kani_compiler_sha,kani_driver:$kani_driver_sha,
              cbmc:$cbmc_sha,kissat:$kissat_sha,cargo_kani:$cargo_kani_sha}}' \
    > "$IDENTITY"

note "[b2] production replay observation"
REPLAY_STATE="$WORK/replay/state"
REPLAY_SCRATCH="$WORK/replay/scratch"
REPLAY_CLAIM="$WORK/replay/claim.json"
rm -rf "$WORK/replay"
mkdir -p "$REPLAY_STATE/data" "$REPLAY_STATE/claims" "$REPLAY_SCRATCH"
if ! "$CLAIM_BIN" --subject "$SUBJECT" --state-root "$REPLAY_STATE" \
    --scratch "$REPLAY_SCRATCH" --pinned-lock "$PINNED_LOCK" \
    --out "$REPLAY_CLAIM" > "$WORK/replay/producer.log" 2>&1; then
    cat "$WORK/replay/producer.log" >&2
    die "replay claim producer failed (operational)"
fi
jq -e \
    --arg target "$TARGET" \
    --arg commit "$COMMIT" \
    --arg tree "$TREE" \
    --arg module "$MODULE_SHA" \
    '
    .schema == "axiom.external-replay-claim.v1" and
    .claim.outcome == "clDisproved" and
    .claim.solverEvidence == false and
    .claim.replayability == true and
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
    (.observation.tagged_error | length) > 0
    ' "$REPLAY_CLAIM" >/dev/null || die "replay claim assertion failed"
B2_CLAIM_SHA="$(sha256sum "$REPLAY_CLAIM" | awk '{print $1}')"
[[ "$(sha256sum "$REPLAY_SCRATCH/src/main.rs" | awk '{print $1}')" == "$PROBE_SOURCE_SHA" ]] \
    || die "replay probe source digest mismatch"
[[ -z "$(git -C "$SUBJECT" status --porcelain)" ]] \
    || die "subject became dirty during replay"

MIRI_STATUS="SKIPPED"
MIRI_STDOUT_SHA=""
MIRI_STDERR_SHA=""
if [[ "$SKIP_MIRI" == "0" ]]; then
    note "[miri] deterministic floating-point cross-check"
    MIRI_OK="1"
    MIRI_OBS_MISMATCH="0"
    for X in a b; do
        MIRI_TARGET="$WORK/miri/target_$X"
        rm -rf "$MIRI_TARGET"
        set +e
        MIRIFLAGS="-Zmiri-deterministic-floats" \
        CARGO_TARGET_DIR="$MIRI_TARGET" \
        timeout "$TIMEOUT_SECONDS" cargo "+$MIRI_TOOLCHAIN" miri run \
            --offline --locked --manifest-path "$REPLAY_SCRATCH/Cargo.toml" \
            > "$WORK/miri/run_$X.stdout" 2> "$WORK/miri/run_$X.stderr"
        MIRI_EXIT=$?
        set -e
        printf '%s\n' "$MIRI_EXIT" > "$WORK/miri/run_$X.exit"
        if [[ "$MIRI_EXIT" -ne 0 ]]; then
            MIRI_OK="0"
            break
        fi
        for EXPECTED in \
            'AXIOM_PROBE_BEGIN' \
            'untagged.json=159.1' \
            'untagged.roundtrip=false' \
            'tagged.roundtrip=false' \
            'direct_f32.roundtrip=true' \
            'AXIOM_PROBE_END'
        do
            if ! grep -Fq "$EXPECTED" "$WORK/miri/run_$X.stdout"; then
                MIRI_OBS_MISMATCH="1"
                break 2
            fi
        done
    done
    [[ -f "$WORK/miri/run_a.stdout" ]] \
        && MIRI_STDOUT_SHA="$(sha256sum "$WORK/miri/run_a.stdout" | awk '{print $1}')"
    [[ -f "$WORK/miri/run_a.stderr" ]] \
        && MIRI_STDERR_SHA="$(sha256sum "$WORK/miri/run_a.stderr" | awk '{print $1}')"
    if [[ "$MIRI_OBS_MISMATCH" == "1" ]]; then
        MIRI_STATUS="OBSERVATION_MISMATCH"
    elif [[ "$MIRI_OK" == "1" ]]; then
        if cmp -s "$WORK/miri/run_a.stdout" "$WORK/miri/run_b.stdout"; then
            MIRI_STATUS="STABLE"
        else
            MIRI_STATUS="NONDETERMINISTIC"
        fi
    else
        MIRI_STATUS="INFEASIBLE"
    fi
    [[ -z "$(git -C "$SUBJECT" status --porcelain)" ]] \
        || die "subject became dirty during Miri"
fi

note "[b1] Kani proof package"
KANI_PKG="$WORK/kani/pkg"
rm -rf "$WORK/kani/pkg" "$WORK/kani/target_ladder" "$WORK/kani/target_run_b"
mkdir -p "$KANI_PKG/src"
cat > "$KANI_PKG/Cargo.toml" <<EOF
[package]
name = "serde-ap-enum-probe"
version = "0.0.0"
edition = "2021"

[dependencies]
serde = { version = "1.0.229", features = ["derive"] }
serde_json = { path = "$SUBJECT", features = ["arbitrary_precision"] }
EOF
cat > "$KANI_PKG/src/lib.rs" <<'EOF'
use serde::Deserialize;

#[derive(Deserialize, Debug)]
#[serde(untagged)]
enum E {
    F(f32),
}

#[kani::proof]
fn ap_enum_deserialization_fails() {
    let back: Result<E, _> = serde_json::from_str("159.1");
    assert!(back.is_err(), "untagged AP enum deserialization unexpectedly succeeded");
}
EOF
cp "$PINNED_LOCK" "$KANI_PKG/Cargo.lock"
[[ "$(sha256sum "$KANI_PKG/Cargo.lock" | awk '{print $1}')" == "$PINNED_LOCK_SHA" ]] \
    || die "Kani package lock digest mismatch"
HARNESS_SHA="$(sha256sum "$KANI_PKG/src/lib.rs" | awk '{print $1}')"

classify_kani() {
    local log="$1"
    local exit_code="$2"
    local out="$3"
    python3 - "$log" "$exit_code" "$out" <<'PY'
import json
import re
import sys
from pathlib import Path

log_path, exit_code, out_path = sys.argv[1], int(sys.argv[2]), sys.argv[3]
text = Path(log_path).read_text(encoding="utf-8", errors="replace")
lower = text.lower()

checks = []
current = None
for line in text.splitlines():
    m = re.match(r"^\s*Check\s+\d+:\s+(.+?)\s*$", line)
    if m:
        current = {"name": m.group(1), "status": None, "description": ""}
        checks.append(current)
        continue
    if current is None:
        continue
    m = re.match(r"^\s*-\s*Status:\s+(SUCCESS|FAILURE|UNDETERMINED)\s*$", line)
    if m:
        current["status"] = m.group(1)
        continue
    m = re.match(r'^\s*-\s*Description:\s*"?(.*?)"?\s*$', line)
    if m:
        current["description"] = m.group(1)

verdict = None
if "VERIFICATION:- SUCCESSFUL" in text:
    verdict = "SUCCESSFUL"
elif "VERIFICATION:- FAILED" in text:
    verdict = "FAILED"

failed = [c for c in checks if c["status"] == "FAILURE"]
undetermined = [c for c in checks if c["status"] == "UNDETERMINED"]
timeout_markers = [
    "cbmc timed out", "harness timed out", "kani timed out",
    "timed out after", "timeout expired",
]
solver_markers = ["cbmc failed", "solver error", "error while loading shared libraries"]

classification = "INFEASIBLE"
reason = ""
if exit_code == 124:
    reason = "external timeout"
elif verdict is None:
    reason = "no verification verdict"
elif verdict == "SUCCESSFUL":
    if failed or undetermined:
        reason = "successful verdict with non-success checks"
    else:
        classification = "SUCCESSFUL"
        reason = "all checks successful"
elif any(m in lower for m in timeout_markers):
    reason = "timeout reported as failed"
elif "out of memory" in lower:
    reason = "out of memory (CBMC resource exhaustion)"
elif any(m in lower for m in solver_markers):
    reason = "solver/encoding failure"
elif undetermined:
    reason = "undetermined check"
elif failed and all("unwinding assertion" in c["description"].lower() for c in failed):
    classification = "UNWINDING"
    reason = "unwinding assertion failed"
elif failed and any("back.is_err" in c["description"] for c in failed):
    classification = "INCONSISTENT"
    reason = "asserted property failed"
elif not checks:
    reason = "verdict without parsed checks"
else:
    reason = "unexpected failed check"

payload = {
    "verdict": verdict,
    "classification": classification,
    "reason": reason,
    "exit_code": exit_code,
    "checks": checks,
}
Path(out_path).write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n",
                          encoding="utf-8")
PY
}

LADDER_JSON="$WORK/kani/ladder.json"
printf '[]\n' > "$LADDER_JSON"
CONFIRMED_BOUND=""
KANI_TERMINAL="INFEASIBLE"
KANI_REASON="no bound executed"
RUN_A_LOG=""
RUN_A_JSON=""
RUN_A_CLASS=""

for N in "${UNWINDS[@]}"; do
    LOG="$WORK/kani/ladder_$N.log"
    JSON="$WORK/kani/ladder_$N.json"
    CLASS="$WORK/kani/ladder_$N.class.json"
    note "[b1] bound $N"
    set +e
    CARGO_TARGET_DIR="$WORK/kani/target_ladder" \
    timeout "$TIMEOUT_SECONDS" cargo kani \
        --manifest-path "$KANI_PKG/Cargo.toml" \
        --harness "$HARNESS" --exact \
        --default-unwind "$N" \
        -Z unstable-options --export-json "$JSON" \
        --harness-timeout 60m \
        > "$LOG" 2>&1
    KANI_EXIT=$?
    set -e
    classify_kani "$LOG" "$KANI_EXIT" "$CLASS"
    CLASSIFICATION="$(jq -r .classification "$CLASS")"
    REASON="$(jq -r .reason "$CLASS")"
    LOG_SHA="$(sha256sum "$LOG" | awk '{print $1}')"
    JSON_SHA=""
    [[ -f "$JSON" ]] && JSON_SHA="$(sha256sum "$JSON" | awk '{print $1}')"
    jq --argjson bound "$N" \
       --arg classification "$CLASSIFICATION" \
       --arg reason "$REASON" \
       --arg log_sha "$LOG_SHA" \
       --arg json_sha "$JSON_SHA" \
       --arg log "$LOG" \
       --argjson exit "$KANI_EXIT" \
       --slurpfile cls "$CLASS" \
       '. + [{bound:$bound,classification:$classification,reason:$reason,
              log:$log,log_sha256:$log_sha,json_sha256:$json_sha,exit_code:$exit,
              checks:$cls[0].checks,class:$cls[0]}]' \
       "$LADDER_JSON" > "$LADDER_JSON.tmp"
    mv "$LADDER_JSON.tmp" "$LADDER_JSON"

    if [[ "$CLASSIFICATION" == "SUCCESSFUL" ]]; then
        CONFIRMED_BOUND="$N"
        KANI_TERMINAL="FORMAL_REFUTED"
        KANI_REASON="bound $N successful with all unwinding assertions passing"
        RUN_A_LOG="$LOG"
        RUN_A_JSON="$JSON"
        RUN_A_CLASS="$CLASS"
        break
    elif [[ "$CLASSIFICATION" == "INCONSISTENT" ]]; then
        KANI_TERMINAL="INCONSISTENT"
        KANI_REASON="$REASON at bound $N"
        break
    elif [[ "$CLASSIFICATION" != "UNWINDING" ]]; then
        KANI_TERMINAL="INFEASIBLE"
        KANI_REASON="$REASON at bound $N"
        break
    fi
done

SEMANTIC_IDENTICAL="false"
RUN_B_LOG=""
RUN_B_JSON=""
RUN_B_CLASS=""
if [[ -n "$CONFIRMED_BOUND" ]]; then
    note "[b1] cold confirmation at bound $CONFIRMED_BOUND"
    RUN_B_LOG="$WORK/kani/run_b_$CONFIRMED_BOUND.log"
    RUN_B_JSON="$WORK/kani/run_b_$CONFIRMED_BOUND.json"
    RUN_B_CLASS="$WORK/kani/run_b_$CONFIRMED_BOUND.class.json"
    set +e
    CARGO_TARGET_DIR="$WORK/kani/target_run_b" \
    timeout "$TIMEOUT_SECONDS" cargo kani \
        --manifest-path "$KANI_PKG/Cargo.toml" \
        --harness "$HARNESS" --exact \
        --default-unwind "$CONFIRMED_BOUND" \
        -Z unstable-options --export-json "$RUN_B_JSON" \
        --harness-timeout 60m \
        > "$RUN_B_LOG" 2>&1
    KANI_B_EXIT=$?
    set -e
    classify_kani "$RUN_B_LOG" "$KANI_B_EXIT" "$RUN_B_CLASS"
    RUN_B_CLASSIFICATION="$(jq -r .classification "$RUN_B_CLASS")"
    if [[ "$RUN_B_CLASSIFICATION" != "SUCCESSFUL" ]]; then
        KANI_TERMINAL="INFEASIBLE"
        KANI_REASON="cold confirmation failed: $RUN_B_CLASSIFICATION"
    else
        python3 - "$RUN_A_CLASS" "$RUN_B_CLASS" "$CONFIRMED_BOUND" \
            "$IDENTITY" "$HARNESS_SHA" "$WORK/results/semantic_a.json" \
            "$WORK/results/semantic_b.json" <<'PY'
import json
import sys
from pathlib import Path

a_path, b_path, bound, identity_path, harness_sha, out_a, out_b = sys.argv[1:8]
identity = json.loads(Path(identity_path).read_text(encoding="utf-8"))
bound = int(bound)
harness_sha = harness_sha

def project(path):
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    checks = sorted(
        [{"name": c.get("name", ""), "status": c.get("status", ""),
          "description": c.get("description", "")} for c in data.get("checks", [])],
        key=lambda c: c["name"],
    )
    return {
        "tools": {
            "kani": identity.get("kani"),
            "cbmc": identity.get("cbmc"),
            "kissat": identity.get("kissat"),
            "kani_rustc": identity.get("kani_rustc"),
            "sha256": identity.get("sha256"),
        },
        "bound": bound,
        "verdict": data.get("verdict"),
        "checks": checks,
        "harness": {
            "name": "ap_enum_deserialization_fails",
            "source_sha256": harness_sha,
            "input": "159.1",
            "assertion": "back.is_err()",
        },
    }

Path(out_a).write_text(json.dumps(project(a_path), indent=2, sort_keys=True) + "\n",
                       encoding="utf-8")
Path(out_b).write_text(json.dumps(project(b_path), indent=2, sort_keys=True) + "\n",
                       encoding="utf-8")
PY
        if cmp -s "$WORK/results/semantic_a.json" "$WORK/results/semantic_b.json"; then
            SEMANTIC_IDENTICAL="true"
        else
            KANI_TERMINAL="INFEASIBLE"
            KANI_REASON="cold confirmation semantic projection differs"
        fi
    fi
fi

if [[ "$KANI_TERMINAL" == "FORMAL_REFUTED" && "$SEMANTIC_IDENTICAL" != "true" ]]; then
    KANI_TERMINAL="INFEASIBLE"
    KANI_REASON="missing stable cold confirmation"
fi

FINAL_TERMINAL="$KANI_TERMINAL"
if [[ "$FINAL_TERMINAL" == "FORMAL_REFUTED" ]]; then
    FINAL_TERMINAL="FORMAL_REFUTED"
fi

RUN_A_LOG_SHA=""
RUN_A_JSON_SHA=""
RUN_B_LOG_SHA=""
RUN_B_JSON_SHA=""
[[ -n "$RUN_A_LOG" && -f "$RUN_A_LOG" ]] && RUN_A_LOG_SHA="$(sha256sum "$RUN_A_LOG" | awk '{print $1}')"
[[ -n "$RUN_A_JSON" && -f "$RUN_A_JSON" ]] && RUN_A_JSON_SHA="$(sha256sum "$RUN_A_JSON" | awk '{print $1}')"
[[ -n "$RUN_B_LOG" && -f "$RUN_B_LOG" ]] && RUN_B_LOG_SHA="$(sha256sum "$RUN_B_LOG" | awk '{print $1}')"
[[ -n "$RUN_B_JSON" && -f "$RUN_B_JSON" ]] && RUN_B_JSON_SHA="$(sha256sum "$RUN_B_JSON" | awk '{print $1}')"

jq -n \
    --arg terminal "$FINAL_TERMINAL" \
    --arg reason "$KANI_REASON" \
    --argjson confirmed_bound "${CONFIRMED_BOUND:-null}" \
    --argjson semantic_identical "$SEMANTIC_IDENTICAL" \
    --arg subject_commit "$COMMIT" \
    --arg subject_tree "$TREE" \
    --arg subject_module "$MODULE_SHA" \
    --arg subject_lock "$SUBJECT_LOCK_SHA" \
    --arg pinned_lock "$PINNED_LOCK_SHA" \
    --arg probe_source "$PROBE_SOURCE_SHA" \
    --arg harness_sha "$HARNESS_SHA" \
    --arg b2_claim_sha "$B2_CLAIM_SHA" \
    --arg miri_status "$MIRI_STATUS" \
    --arg miri_stdout_sha "$MIRI_STDOUT_SHA" \
    --arg miri_stderr_sha "$MIRI_STDERR_SHA" \
    --arg run_a_log_sha "$RUN_A_LOG_SHA" \
    --arg run_a_json_sha "$RUN_A_JSON_SHA" \
    --arg run_b_log_sha "$RUN_B_LOG_SHA" \
    --arg run_b_json_sha "$RUN_B_JSON_SHA" \
    --slurpfile identity "$IDENTITY" \
    --slurpfile ladder "$LADDER_JSON" \
    '{
      schema: "axiom.formal-witness-result.v1",
      lane: "serde_ap_enum",
      phase: "E",
      contract: "docs/spec/formal_witness_lane_contract.md",
      subject: {commit:$subject_commit,tree:$subject_tree,moduleSha256:$subject_module,
                lockSha256:$subject_lock,pinnedProbeLockSha256:$pinned_lock},
      tools: $identity[0],
      harness: {name:"ap_enum_deserialization_fails",sourceSha256:$harness_sha,
                input:"159.1",assertion:"back.is_err()",
                package:"serde-ap-enum-probe",probeSourceSha256:$probe_source},
      b2: {claimSha256:$b2_claim_sha,observed:true,
           serializedJson:"159.1",untaggedRoundtrip:false,
           taggedRoundtrip:false,directF32Roundtrip:true},
      miri: {status:$miri_status,stdoutSha256:$miri_stdout_sha,
             stderrSha256:$miri_stderr_sha,
             flags:"-Zmiri-deterministic-floats",
             role:"UB/execution cross-check only; not a proof"},
      b1: {ladder:$ladder[0],confirmedBound:$confirmed_bound,
           semanticIdentical:$semantic_identical,
           runA:{logSha256:$run_a_log_sha,jsonSha256:$run_a_json_sha},
           runB:{logSha256:$run_b_log_sha,jsonSha256:$run_b_json_sha}},
      terminal: $terminal,
      mapping: (if $terminal == "FORMAL_REFUTED" then "BUG_SUSPECTED"
                elif $terminal == "INCONSISTENT" then "escalation-only"
                else "no-verdict" end),
      formalVerificationComplete: false,
      reason: $reason,
      phaseF: "not-authorized; requires product-contract amendment"
    }' > "$RESULT"

note "[result] $RESULT"
jq -r '"terminal=\(.terminal) mapping=\(.mapping) bound=\(.b1.confirmedBound) miri=\(.miri.status) reason=\(.reason)"' "$RESULT"
[[ -z "$(git -C "$SUBJECT" status --porcelain)" ]] \
    || die "subject dirty after all runs"

case "$FINAL_TERMINAL" in
    FORMAL_REFUTED) exit 0 ;;
    INCONSISTENT) exit 1 ;;
    *) exit 2 ;;
esac