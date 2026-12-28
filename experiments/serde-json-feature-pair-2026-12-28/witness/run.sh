#!/usr/bin/env bash
# Feature-pair runtime witness (issue #982 AC3: C3 / C4 / C8).
# Usage: SERDE_JSON_PATH=/tmp/axiom-serde-json experiments/serde-json-feature-pair-2026-12-28/witness/run.sh
set -euo pipefail
subject="${SERDE_JSON_PATH:?set SERDE_JSON_PATH to the pinned serde_json checkout}"
if [[ ! -f "$subject/Cargo.toml" ]]; then
  echo "SERDE_JSON_PATH does not name a crate: $subject" >&2
  exit 2
fi
here="$(cd "$(dirname "$0")" && pwd)"
harness="$(mktemp -d)"
trap 'rm -rf "$harness"' EXIT
mkdir -p "$harness/src"
cat > "$harness/Cargo.toml" <<TOML
[package]
name = "serde-json-feature-pair-witness"
version = "0.0.0"
edition = "2021"

[features]
default = []
arbitrary_precision = ["serde_json/arbitrary_precision"]
float_roundtrip = ["serde_json/float_roundtrip"]

[dependencies]
serde_json = { path = "$subject" }
TOML
cp "$here/main.rs" "$harness/src/main.rs"
for feature in default arbitrary_precision float_roundtrip; do
  for i in 1 2 3; do
    if [[ "$feature" == "default" ]]; then
      out="$(cd "$harness" && cargo run --quiet --offline)"
    else
      out="$(cd "$harness" && cargo run --quiet --offline --features "$feature")"
    fi
    echo "$feature run$i: $out"
  done
done
