#!/usr/bin/env python3
"""Local preflight for docs/evidence text that landing-only gates judge.

The PR venue runs only `secret-scan`; `nlid` and `script-scan` first run in
`merge_group`.  Two recurring, deterministic ejections were:

  * a full synthetic cache key in an evidence note -> `generic-api-key`
    (gitleaks entropy floor is crossed by a 32-hex tail);
  * a block of inline-code status lines -> `nlid` classified the stripped
    remainder ("-> PASS (292 run blocks, 0 failures)") as `qug`.

This script is a *local* signal, not a replacement for the authoritative
detectors.  It inspects added lines against `<base>` in the working tree by
default (staged + unstaged tracked changes), or against `<base>...HEAD` with
`--committed`.  Secret-shaped values are checked in docs and prose files;
the nlid shape is checked in Markdown/text prose only.

Usage:
    python3 tools/ci/docs_text_preflight.py [--base origin/main] [--committed] [--strict]

Exit codes: 0 = no error (warnings allowed unless --strict), 1 = error.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys

CACHE_KEY_RE = re.compile(r"axiom-b-[0-9a-f]{40}-[0-9a-f]{64}")
HEX_RUN_RE = re.compile(r"(?<![0-9a-fA-F])[0-9a-fA-F]{16,}(?![0-9a-fA-F])")
KEYWORD_RE = re.compile(r"(?i)\b(key|keys|cache|token|secret)\b")
INLINE_CODE_RE = re.compile(r"`[^`]*`")
WORD_RE = re.compile(r"[A-Za-z]{2,}")
RISK_MARK_RE = re.compile(r"(?i)\bPASS\b|→|✅|❌")
PROSE_SUFFIXES = (".md", ".mdx", ".txt", ".rst")


def git_diff(base: str, committed: bool) -> str:
    revspec = f"{base}...HEAD" if committed else base
    proc = subprocess.run(
        ["git", "diff", "--unified=0", "--no-color", revspec, "--"],
        capture_output=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            proc.stderr.decode("utf-8", errors="replace").strip() or "git diff failed"
        )
    return proc.stdout.decode("utf-8", errors="replace")


def is_prose(path: str) -> bool:
    return path.lower().endswith(PROSE_SUFFIXES)


def is_doc_surface(path: str) -> bool:
    return path.lower().startswith("docs/") or is_prose(path)


def resolve_base(explicit: str | None) -> str | None:
    candidates = [explicit] if explicit else ["origin/main", "main", "HEAD~1"]
    for ref in candidates:
        if not ref:
            continue
        probe = subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", ref],
            text=True,
            capture_output=True,
        )
        if probe.returncode == 0:
            return ref
    return None


def nlid_risk(line: str) -> bool:
    stripped = INLINE_CODE_RE.sub("", line).strip()
    if len(stripped) < 20:
        return False
    words = WORD_RE.findall(stripped)
    return len(words) <= 6 and bool(RISK_MARK_RE.search(stripped))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", help="base ref (default: origin/main, main, HEAD~1)")
    ap.add_argument(
        "--committed",
        action="store_true",
        help="check <base>...HEAD instead of the working tree",
    )
    ap.add_argument("--strict", action="store_true", help="treat warnings as errors")
    args = ap.parse_args()

    base = resolve_base(args.base)
    if base is None:
        print("[WARN] docs-text-preflight: no base ref found; skipping")
        return 0

    try:
        diff = git_diff(base, args.committed)
    except RuntimeError as exc:
        print(f"[FAIL] docs-text-preflight: {exc}")
        return 1

    path = None
    errors: list[str] = []
    warnings: list[str] = []

    for raw in diff.split("\n"):
        if raw.startswith("+++ "):
            target = raw[4:]
            path = None if target == "/dev/null" else (
                target[2:] if target.startswith("b/") else target
            )
            continue
        if raw.startswith("---") or raw.startswith("@@"):
            continue
        if not raw.startswith("+") or path is None:
            continue
        line = raw[1:]
        if is_doc_surface(path) and CACHE_KEY_RE.search(line):
            errors.append(
                f"{path}: synthetic cache key (axiom-b-<sha1>-<sha256>) may trip "
                "gitleaks generic-api-key; keep only a <=9-char tail"
            )
            continue
        if is_doc_surface(path) and KEYWORD_RE.search(line):
            for token in HEX_RUN_RE.findall(line):
                if len(token) >= 20:
                    errors.append(
                        f"{path}: {len(token)}-hex value next to a key/cache word "
                        "may trip gitleaks generic-api-key; keep only a <=9-char tail"
                    )
                    break
        if is_prose(path) and nlid_risk(line):
            warnings.append(
                f"{path}: low-prose status/inline-code line may be misclassified "
                "by nlid (seen: qug); rewrite as a prose sentence"
            )

    for msg in errors:
        print(f"[FAIL] {msg}")
    for msg in warnings:
        print(f"[WARN] {msg}")

    if errors or (args.strict and warnings):
        print(
            f"docs-text-preflight: {len(errors)} error(s), {len(warnings)} warning(s)"
        )
        return 1
    print(f"docs-text-preflight: OK ({len(warnings)} warning(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
