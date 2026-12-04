#!/usr/bin/env bash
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
cat > "$harness/Cargo.toml" <<EOF
[package]
name = "serde-json-c3-witness"
version = "0.0.0"
edition = "2021"

[features]
default = []
arbitrary_precision = ["serde_json/arbitrary_precision"]

[dependencies]
serde_json = { path = "$subject" }
EOF
cp "$here/main.rs" "$harness/src/main.rs"

run_once() {
  local feature="$1"
  if [[ "$feature" == "default" ]]; then
    cargo run --quiet --manifest-path "$harness/Cargo.toml"
  else
    cargo run --quiet --manifest-path "$harness/Cargo.toml" --features arbitrary_precision
  fi
}

for feature in default arbitrary_precision; do
  first="$(run_once "$feature")"
  second="$(run_once "$feature")"
  third="$(run_once "$feature")"
  if [[ "$first" != "$second" || "$first" != "$third" ]]; then
    echo "witness is not deterministic for $feature" >&2
    exit 1
  fi
  printf '%s\n' "$first"
done