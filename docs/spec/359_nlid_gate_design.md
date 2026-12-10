# 359 — NLID / tree-mode / escape-decoding extension of `publication-integrity` (design)

**Status**: Design, ratified in part (PR-1, 2026-12-01; PR-2 activation, 2026-12-01).
PR-1 implements tree scope (`--mode tree`), Migration/Strict adjudication, the
fail-closed mode matrix, the tree digest/binding, and the declared-asset decision in the
evaluator, with tests in `tests/ci/`. PR-2 enables escape/entity decoding in the
production policy and wires the pure decode test into CI. The workflow still invokes
`--mode diff`; switching it to tree mode and generating the Migration baseline remain a
later activation. Targets issue #359. This document is a `docs/spec/**` PRODUCT artifact.
**Constraints it serves**: ADR-0045 (Accepted), ADR-0050 §c (NLID detector pin),
`english_only_policy.md` (§5 modes, §7 criteria, §9 pinning, §10 UNKNOWN, §12 report
shape), ADR-0044 (the Script allowlist this extends), and
`publication_integrity_gate.md` §3.6.
**Class**: research/design. Nothing here authorizes a workflow or policy activation;
those are separate break-glass / epoch acts (see §5).

> **Lane note (2026-12-10, #1184)**: this design predates ADR-0054. The
> "App-17 break-glass + epoch rotation" lane in §5.2 applies only to a change
> that triggers a `tws_*` hard fail (writer-set protected fields, producer pins,
> producer identity). A change confined to the plain manifest paths listed in
> that table (including `publication-integrity.yml` and the manifest file
> itself) now produces only `mismatch:<path>`, is auto-admitted by the App, and
> lands through the normal merge queue.

> **Implementation status (2026-12-01, PR-1; updated PR-2).** The evaluator implements
> the mode matrix, `--mode tree` (full in-scope set from the provenance SSOT), the
> deterministic tree digest (`binding.treeSha` + `binding.treeDigestSha256`), Migration
> findings-identity baseline compare, Strict adjudication, and the declared-asset decision
> (images/PDFs/LFS pointers are assets, not prose). The pure tests
> (`tests/ci/test_nlid_classify.nim`, `tests/ci/test_publication_decode.nim`) and the
> end-to-end gate-tool harness (`tests/ci/test_publication_gate_tools.nim`) pin these
> behaviours. Escape/entity decoding is now **ENABLED** in the production policy
> (`decode.enabled: "true"`): each judged line is decoded before the Script/NLID judges,
> so the ASCII-escape channel closes; a malformed escape is a blocking UNKNOWN. The NLID
> sub-job runs on `merge_group`/`schedule`/`workflow_dispatch` with a sha256-pinned
> Node+franc-min closure. The production landing invocation remains
> `--dimension script-scan --mode diff`; tree-mode production activation and a generated
> tree baseline remain later.

## 0. Ratified decisions (issue #359 PR-1)

The Architect ratified these five decisions; PR-1 implements them and `tests/ci/` pins
them:

1. Per-unit classification UNKNOWN is **NON-blocking under Migration** and **BLOCKING
   under Strict** (`english_only_policy.md` §10).
2. Images, PDFs, and Git-LFS pointer blobs are **DECLARED OUT-OF-SCOPE** assets (no OCR).
   A pointer blob is never scanned as prose; it is a declared asset, not a text finding.
3. The Migration baseline is **findings-identity based** (a content-digest multiset per
   path), carries `originCommit`, and is a generated, offline-reviewed artifact whose
   sha256 is bound in the report (`binding.baselineSha256`).
4. Strict runs only when explicitly requested; it consults no baseline, any finding
   FAILs, and UNKNOWN outranks FAIL.
5. Unsupported or contradictory mode combinations **FAIL-CLOSED** (UNKNOWN, exit 2),
   never silently ignored (validated before any I/O).

---

## 1. Verified facts — what the current Script scan does, and its provenance-blind spots

### 1.1 The current dimension, exactly

- **Claim** (`compliance/policy/script-scan-policy.yml:53`): "the landing diff introduces no
  Unicode code point whose Script property is outside {ASCII range, Latin, Greek, Common,
  Inherited}, except exact-path product i18n exemptions."
- **Scope** = `added-lines` (`script-scan-policy.yml:26`, enforced in the policy loader —
  `tools/ci/publication_script_eval.nim:255-256`). Only `+` lines of the diff are collected;
  `-` lines are discarded outright (`publication_script_eval.nim:486-491`). A touched line
  is re-judged whole (the "touched-line trap", `docs/spec/publication_script_scan_quirks.md`
  lines 27-45).
- **Detector** = ripgrep 14.1.0, pattern built at `publication_script_eval.nim:693-696`
  (`[^` + ASCII range + the four allowed `\p{...}` classes + `]`), default ripgrep engine
  (Unicode 15.0). The allowed Script set is the closed constant `AllowedScriptNames`
  (`publication_script_eval.nim:43`), cross-checked against the policy at `:267-278`.
- **Exempt paths** are exact paths, no wildcards (`publication_script_eval.nim:280-289`);
  today only `data/i18n/ko.json` (`script-scan-policy.yml:39-41`). Exempt-path liveness is
  itself fail-closed (`publication_script_eval.nim:568-572`).
- **Verdict** is the closed set PASS / FAIL / UNKNOWN, computed from `unknowns`/`violations`
  only (`publication_script_eval.nim:740-743`); UNKNOWN outranks FAIL; exit 0/1/2
  (`:793-796`). The report (`:753-778`) binds policy sha256, ripgrep version + binary
  sha256, git version, base/head/merge-base SHAs, and a sha256 of the diff text.
- Fail-closed UNKNOWNs include invalid UTF-8, quoted/ambiguous paths, submodules, binary
  documents, missing/version-mismatched tools (`publication_script_eval.nim:145-196`,
  `:611-677`, `:531-566`).

### 1.2 Where the six-dimension gate binds it

- `tools/ci/publication_report.nim:58-59` declares the closed dimension set
  (`secret-scan, license-scan, dependency-scan, provenance, sbom, script-scan`) and the
  venue split at `:63-65` (`pull_request` -> {secret-scan}; `merge_group|schedule|
  workflow_dispatch` -> all dimensions; anything else -> FAIL). A required sub-job that is
  not exactly `success` is a missing verdict -> UNKNOWN (`:171-183`); a `success` for a
  non-required dimension is a BLOCKER (`:188-192`); a report present for a non-required
  dimension is gating drift -> UNKNOWN (`:249-252`). Only `script-scan` currently has its
  report commit binding enforced (`:217-227`).
- `.github/workflows/publication-integrity.yml:683-693` runs `script-scan` only at landing
  venues, pins the ripgrep tarball by sha256 (`:699-704`), and calls the evaluator with
  `--policy --rg --head --base --repo-root --out` (`:737-743`). The aggregator job
  `publication-integrity` is the sole required context and must never be skipped
  (`:759-766`).

### 1.3 Provenance-blind spots (the issue's premise, confirmed)

The exact claim deliberately excludes the following (carried into every report as
`declaredLimitations`, `script-scan-policy.yml:55-63`):

| blind spot | why the Script detector misses it | evidence |
|---|---|---|
| Latin-script non-English prose (French, Spanish, German) | Script = Latin is allowlisted; language is never examined | `script-scan-policy.yml:56`; `publication_script_scan_quirks.md:163` |
| Greek prose | Greek is allowlisted on purpose (math notation) | `script-scan-policy.yml:57` |
| Unicode escapes (backslash-u escaped Hangul) | **CLOSED by decode (PR-2)**: ASCII bytes are decoded before judging, so escaped Hangul FAILs; context-insensitive over-decoding is a declared limitation | `script-scan-policy.yml` (`decode.enabled: "true"`); `publication_decode.nim`; `test_publication_decode.nim` |
| HTML numeric/named entities (e.g. the decimal entity for Hangul) | **CLOSED by decode (PR-2)**: decoded against the pinned WHATWG table before judging | same |
| Percent-encoded UTF-8 (`%ED%95%9C...`) | ASCII bytes | `publication_script_scan_quirks.md:161` (undeclared) |
| Images / binaries outside `documentExtensions` | binary-skipped, not OCR'd | `script-scan-policy.yml:60`; `publication_script_eval.nim:628-633` |
| GitHub conversation text (PR titles/bodies/issues/reviews/commits) | not in any tree scan | `script-scan-policy.yml:61`; `english_only_policy.md:53-63` |
| Non-UTF-8 encodings (EUC-JP, Shift-JIS, ...) | only lines `isValidUtf8` sees are blocked | `publication_script_scan_quirks.md:156-169` |
| Non-prose string data inside JSON/JSONL | treated as data, not prose | `english_only_policy.md:51-55` |

The issue adds (a) a full-tree mode so pre-existing debt becomes visible, (b) decode-before-
judge so the ASCII-escape channel closes, and (c) an NLID dimension so Latin-script
non-English prose is caught. This design covers each.

---

## 2. Design

Two orthogonal axes, both already named in `english_only_policy.md`:

- **Scope**: `diff` (added lines — today's behavior) vs `tree` (the full in-scope set at the
  judged commit). This is the `--mode diff|tree` the issue asks for.
- **Adjudication**: `migration` (findings baseline; increase = FAIL, resolved = PASS) vs
  `strict` (full tree, no baseline, zero findings). This is `english_only_policy.md:91-118`.

`script-scan` today is effectively `--mode diff` with no baseline (its added-lines scope is
itself the ratchet). The extension makes both axes explicit without changing the existing
verdict semantics. The **in-scope set** is derived, never re-declared: paths declared
`ORIGINAL` in `compliance/provenance/source-origin.yml` (today `src/** tests/** tools/**
data/** config/** compliance/** docs/** experiments/**` plus declared roots;
`source-origin.yml:31-229`), minus `THIRD_PARTY` exclusions and NON_PROSE
(`english_only_policy.md:66-77`). A path declared in no class is UNKNOWN, never
`AXIOM_OWNED` by default (`english_only_policy.md:75-76`).

### 2.1 Escape / entity decoding (decode-before-judge)

Decoding runs once, on each in-scope text unit, **before** both the Script detector and the
NLID detector read it. It is a pure `string -> string` transform (no I/O), deterministic, and
fail-closed on malformed input. A single left-to-right pass recognises the `\` and `&` lead
characters and emits decoded output; every other byte passes through unchanged (so there is no
double decoding — `&amp;lt;` decodes once to `&lt;`, not twice).

**Channels decoded:**

1. Unicode escapes (JS/JSON/C/Python forms):
   - `\uHHHH` — exactly 4 hex digits; two adjacent high/low surrogates combine into one code
     point (surrogate-pair rule), as JSON/JS decode. A lone surrogate is invalid -> UNKNOWN.
   - `\u{HEX}` and `\UHHHHHHHH` — braced and 8-digit forms.
   - `\xHH` — 2 hex digits, decoded as the code point U+00HH.
   - A bare backslash not followed by a recognised escape sequence is left verbatim (it is
     not a live escape); the byte is ASCII either way, so leaving it does not create a bypass.
2. HTML character references (WHATWG HTML Standard §13.2.5 "character references"):
   - Numeric: `&#DDD;` (decimal) and `&#xHHH;` (hex). Decode per the spec's replacement rules
     (U+0000, out-of-range, and surrogate code points -> U+FFFD).
   - Named: `&name;` resolved against a **pinned, vendored** WHATWG `entities.json` bound by
     sha256 (see §2.6 / §3). An unrecognised `&name;` is left verbatim (not a live reference;
     ASCII either way).

**Why decode unconditionally (context-insensitive):** the evaluator cannot know whether a
`\uD55C` occurrence is a live escape in the file's language or literal prose. Decoding
unconditionally errs toward FAIL (a literal escape-looking string is judged post-decode) and
never toward a silent PASS — the fail-closed direction (`english_only_policy.md:204-226`).
Over-decoding (a quoted example that *shows* an escape) is recorded as a declared limitation,
not silently reconciled.

Decoding is a pure function; it must be covered by unit fixtures so a change to it is a
reviewable, test-pinned event (the same posture as the Script pattern).

### 2.2 `--mode tree` (full-tree scope)

- `--mode diff` (default): unchanged — collect `+` lines from `<base>..<head>` and scan them
  (`publication_script_eval.nim:574-677`).
- `--mode tree`: enumerate the in-scope set at `<head>` with `git ls-tree -r -l HEAD` (blobs
  only; a gitlink in scope is UNKNOWN, mirroring the diff path at
  `publication_script_eval.nim:624-627`), read each blob with `git show <head>:<path>`
  (`:360-364`), decode (§2.1), and scan the full content. The report binds a **tree digest** =
  sha256 over the sorted (path, blob-oid, decoded-content-sha256) tuples — a machine-stable
  identity, deterministic and independent of the working tree.
- **Migration vs Strict** (`--scan-mode`):
  - `migration`: per-path finding counts compared to a baseline
    (`data/english_only/nlid_baseline.json` for NLID; the Script analogue for tree-mode
    script). `count > baseline`, or a new path with findings and no baseline entry -> FAIL;
    `count < baseline` -> PASS (resolved). Absent baseline in migration -> UNKNOWN
    (`english_only_policy.md:100-103`).
  - `strict`: no baseline (a baseline file present in strict -> UNKNOWN,
    `english_only_policy.md:108-118`); any finding -> FAIL; terminal criteria
    `disallowedScript = nonEnglish = unknown = koreanLocaleAssets = 0`
    (`english_only_policy.md:159-175`).
- PR-1 implements **both** modes in the evaluator and pins them with tests
  (`tests/ci/test_publication_gate_tools.nim`). The workflow still invokes only
  `--mode diff`; tree/Migration/Strict activation and a generated baseline are a later PR
  (PR-2), so no landing verdict changes yet. Per-unit UNKNOWN is non-blocking under
  Migration and blocking under Strict (decision 1).

### 2.3 The NLID dimension

Natural-language identification over the same decoded, in-scope units. A "unit" is a coherent
prose span. For prose file types Phase 1 aggregates **consecutive added prose lines into
paragraph blocks**: structural lines (markdown headings, fenced code), pure hexadecimal data
anchors (an unspaced 32+ character digest, e.g. the 64-character sha256 anchors in
`data/*.txt`), and lines with no alphabetic prose are excluded, inline code and link markup are
stripped, and consecutive prose lines are joined so `franc` has the trigram mass it needs.
Non-prose data carriers (JSON string values) use **per-string** units.

**Why blocks, not lines (measured 2026-12-01, issue #359).** `franc-min` normalizes its top
language to confidence `1.0`, so the confidence floor cannot reject a bad guess. Judged
per-line, short English fragments — a heading, a bullet, a code-dominated line — were
classified `fra`/`nld`/`tgl` at `1.0` and failed the dimension. The same English text judged
as a contiguous block is `en`, while French and Spanish prose stay non-English (see the
NEG-LATIN and FP-BLOCK fixtures). A per-unit class the detector cannot classify (a span below
the declared minimum length, an `und` guess, or a below-floor guess) is **UNKNOWN** — never
`en` (`english_only_policy.md` §10; ADR-0050 §c.3). Per-unit UNKNOWN is reported and, under
Migration, does not by itself fail the verdict; it blocks under Strict.

Criterion counters are reported **separately and never summed** (`english_only_policy.md:121-138`):
`nonEnglish`, `unknown`, `belowConfidenceFloor`, plus the pre-existing `disallowedScript` and
`koreanLocaleAssets`. These map to the report shape in `english_only_policy.md:239-270`.

### 2.4 Exact evaluator input/output contract

One process boundary adjudicates both sub-claims: a Nim evaluator that shells out to pinned
external tools (ripgrep for Script; the pinned NLID runner for language). No language runtime
is added to Nim product code — the runner is an external pinned process, exactly as ripgrep is
today (`publication_script_eval.nim:697-699`). The evaluator's own compilation remains
`nim c ... publication_script_eval.nim` with the lockfile-pinned `checksums` package
(`workflow:726-730`).

**Invocation (CLI) — one binary, a dimension selector:**

```
vsi_script_eval
  --dimension script-scan|nlid
  --mode diff|tree                     # scope; default diff
  --scan-mode migration|strict         # adjudication; required for tree, default migration
  --policy compliance/policy/script-scan-policy.yml
  --repo-root .
  --head <40-hex> --base <40-hex>      # base validated per mode as today
  --rg <ripgrep-14.1.0>                # Script detector
  --nlid-runner <path/to/node>         # NLID runner (pinned process)
  --nlid-model <path/to/data.js>       # model weights; sha256 vs policy
  --nlid-entities <path/to/entities.json>   # pinned WHATWG table (sha256 vs policy)
  --baseline <data/english_only/nlid_baseline.json>   # migration only
  --glossary data/translation_lineage/glossary-en-v1.yml   # sha256 recorded
  --out <report.json>
```

Unknown option / missing required input -> exit 2 (UNKNOWN), as today
(`publication_script_eval.nim:59-91`). `--dimension nlid --mode diff` judges NLID over added
lines (the Phase-1 ratchet); `--mode tree` scopes it to the full in-scope set.

**Output report (JSON), dimension-scoped, closed verdict set:**

```json
{
  "schemaVersion": 2,
  "dimension": "nlid",
  "claim": "<policy claim for this dimension>",
  "verdict": "PASS",
  "mode": {"scope": "tree", "scanMode": "migration"},
  "policy": {"path": "...", "sha256": "<64-hex>"},
  "detectors": [
    {"id": "nlid", "name": "franc-min", "version": "6.2.0",
     "sha256": "<artifact sha256>", "modelSha256": "<data.js sha256>",
     "glossarySha256": "<64-hex>", "entitiesSha256": "<64-hex>",
     "runner": {"name": "node", "version": "22.11.0", "sha256": "<node binary sha256>"}},
    {"id": "script", "name": "ripgrep", "version": "14.1.0", "sha256": "<rg binary sha256>"}
  ],
  "binding": {"baseSha": "...", "headSha": "...", "treeSha": "...",
              "treeDigestSha256": "<sorted (path,blob,content) digest>"},
  "baseline": {"path": "...", "sha256": "<64-hex>", "originCommit": "<40-hex>"},
  "metrics": {"scannedFiles": 0, "matchedFiles": 0, "findings": 0, "codePoints": 0},
  "criteria": {"nonEnglish": 0, "unknown": 0, "belowConfidenceFloor": 0,
               "disallowedScript": 0, "koreanLocaleAssets": 0},
  "findings": [{"path": "...", "unit": 12, "textDigest": "<sha256>",
                "detected": "fr", "confidenceFloor": 0.9, "postDecode": true}],
  "unknowns": ["..."],
  "declaredLimitations": ["..."]
}
```

The **script-scan** report keeps its current shape and gains `mode`, `detectors[]`,
`binding.treeSha`/`treeDigestSha256` in tree mode, and a `postDecode` provenance bit per
violation. `violations[]` stays `{path, line, codePoint}` (`publication_script_eval.nim:730`)
plus `postDecode`.

### 2.5 Verdict folding into `publication_report.nim`

- Add `"nlid"` to `Dimensions` (`publication_report.nim:58-59`). It becomes a landing-required
  dimension automatically because `requiredDimensions` returns all of `Dimensions` for landing
  (`:77-82`). The required **context name** `publication-integrity` and the required-check set
  are unchanged — only a sub-job is added (ADR-0045 (e),(f)).
- Extend the commit-binding enforcement from `if d == "script-scan"` (`:217-227`) to the set
  `["script-scan", "nlid"]`. A report bound to another commit is a BLOCKER; a report with no
  bound commit is UNKNOWN — exactly as `script-scan` behaves today. A stale NLID report is not
  this gate's verdict.
- NEG-SKIP-01 is structural: a skipped `nlid` sub-job yields `result=skipped` -> UNKNOWN
  (`:176-181`); a missing `--job nlid` -> "result NOT REPORTED" -> UNKNOWN (`:182-183`). The
  aggregator itself never skips (`workflow:759-766`).
- Preflight parity (2026-12-04 amendment): `nlid` is now in the preflight required set
  (`{secret-scan, nlid, script-scan}`), so the workflow runs the `nlid` job at
  `pull_request` with the PR base. The landing verdict remains canonical. A report
  bound to another commit is a BLOCKER and a missing binding is UNKNOWN at both
  venues.
- The aggregator report schemaVersion bumps 2 -> 3 and the seventh entry appears in
  `dimensions` (`publication_report.nim:267-293`). `venueSemantics`,
  `canonicalLandingVerdict`, and the PASS/FAIL/UNKNOWN fold (`:263-266`) are unchanged.
- **UNKNOWN outranks FAIL** is already implemented by the fold order
  (`unknowns` checked before `blockers`, `:263-266`) and is not altered. This is the AGENTS.md
  §0.3/§0.9 fail-closed guarantee and must remain test-pinned (see §4).

### 2.6 `script-scan-policy.yml` amendments (and why not a new policy file)

To keep the policy + evaluator change in the queue-landable surface-38 lane (§5) and touch only
the App-17 workflow at break-glass time, the NLID policy is carried as a nested block inside
the **existing** `compliance/policy/script-scan-policy.yml` (already surface-38 —
`merge_admission.json:99`), not a new policy file:

```yaml
scope: "added-lines"           # default scope stays added-lines; tree is a mode, not a new file
modes:
  - "diff"
  - "tree"
decodeChannels:
  - "unicode-escape"
  - "html-character-reference"
nlid:
  detector: "franc-min"
  version: "6.2.0"
  artifactSha256: "<tarball sha256>"
  modelSha256: "<data.js sha256>"
  glossaryPath: "data/translation_lineage/glossary-en-v1.yml"
  glossarySha256: "<64-hex>"
  entitiesSha256: "<whatwg entities.json sha256>"
  runner: "node"
  runnerVersion: "22.11.0"
  runnerSha256: "<node binary sha256>"
  confidenceFloor: "0.90"
  minimumLength: "40"
  baseline: "data/english_only/nlid_baseline.json"
claim: <updated to name both the Script criterion and the NLID criterion>
declaredLimitations: <rewritten: escapes/entities now DECODED; Latin-script non-English now
  covered by NLID; images/PDF and conversation text remain declared limitations>
```

Note on the restricted YAML subset (`tools/ci/publication_yaml.nim:1-34`): it supports a map
whose values are quoted scalars, `- ` lists of quoted scalars, and flat mappings. A nested
map (`nlid:` -> scalars) is one level under the root and parses today, but the exact nesting
depth must be confirmed with a parser fixture in the same PR that lands the policy edit; if
deeper nesting is rejected, flatten to dotted keys (`nlidDetector`, `nlidVersion`, ...). Every
numeric value is a **quoted string** because the subset only parses quoted scalars
(`publication_yaml.nim:87-92`).

Every digest above is a binding only once written here; a missing digest is UNKNOWN, never a
pass (`english_only_policy.md:199-207`). The **findings baseline**
(`data/english_only/nlid_baseline.json`) is a measurement origin, not an exemption list
(`english_only_policy.md:113-118`).

---

## 3. Model choice

### 3.1 Recommendation: `franc-min` 6.2.0 (MIT)

Consistent with the already-Accepted ADR-0050 §c pin.

| property | value | basis |
|---|---|---|
| name / version | `franc-min` 6.2.0 | ADR-0050 §c.1 |
| artifact sha256 | `82417c7fe3778988b00b1b0c4db783b583ce9c8321dd7279f7a7f67709686654` (tarball `franc-min-6.2.0.tgz`, 55,071 B; unpacked 126,936 B) | ADR-0050 §c.1 — re-measure and bind at implementation |
| modelSha256 | `8a9e225daa848446d520eefa658cae854bc945a6ae871547603f46f8323f148c` (`package/data.js`, 102,603 B — the trigram profile table = the model) | ADR-0050 §c.1 |
| transitive pins | `trigram-utils@2.0.1`, `n-gram@2.0.2`, `collapse-white-space@2.1.0` (all MIT, both leaves dependency-free) | ADR-0050 §c.1 |
| licence | **MIT** — already in `allowedLicenses` (`license-policy.yml:33-36`); no new declaration | ADR-0050 §c.2 |
| size | ~55 KB tarball; ~127 KB unpacked; ~103 KB model | ADR-0050 §c.1 |
| determinism | trigram + script frequency distance; no RNG, no network, no per-run download | ADR-0050 §c.3; `english_only_policy.md:200-203` |
| runner | Node (JS) as a separate process at the I/O boundary; nothing enters the shipped CLI, no Nim runtime | ADR-0050 §c.3 |

**Why MIT matters mechanically:** the license evaluator reads `allowedLicenses`
(`publication_license_eval.nim:252-255`) and treats any detected atom that is neither the
file's declared license nor an attribution entry as a violation (`:335-347`). Only
`LicenseRef-Axiom-SAL-1.0, MIT, Apache-2.0, Zlib, CC-BY-4.0` are allowed
(`license-policy.yml:28-48`); the denied families are GPL/AGPL/LGPL/CC-BY-NC/CC-BY-ND/SSPL/
BUSL/Proprietary (`license-policy.yml:56-64`). `franc-min`'s entire closure is MIT, so it
passes with zero provenance/attribution churn. `CC-BY-SA-3.0` is neither in the allowlist nor
in the denied families, but ShareAlike on a redistributed model is exactly the contamination
risk ADR-0050 rejects.

**Determinism / SLSA-style pinned supply (5 checks, each mismatch -> UNKNOWN):**

1. Install the four pinned packages from a committed lockfile (`npm ci` with integrity hashes)
   or download the `franc-min` tarball and verify its sha256 before extraction — mirroring the
   ripgrep and syft patterns (`workflow:699-708`, `:620-629`).
2. Independently recompute `sha256(data.js)` and compare to `modelSha256`.
3. Pin the Node runtime exactly (`actions/setup-node@<sha>`); record `node --version` and the
   node binary sha256; mismatch vs policy -> UNKNOWN.
4. Recompute the WHATWG `entities.json` sha256 and compare to `entitiesSha256`.
5. The report binds artifact + model + glossary + policy + runner digests (§2.4).

**Install without a banned extension:** `.js` is not an allowed extension
(`src/gate/runners/language_ban_gate.nim:51-55,210,257`; allowed set is `.nim .lean .md .toml
.nims .lock .feature .json .yaml .yml ...`). Do **not** commit a `.js` shim. The language-ban
gate judges *staged* files (`language_ban_gate.nim:157-161,186-199`), so this design recommends a
`node -e`/heredoc adapter emitted to `$RUNNER_TEMP` at run time (never staged) that maps stdin
lines to `{line, lang, confidence}` JSON. The adapter text lives as a reviewable heredoc in the
workflow. The Nim evaluator invokes `node` as the external binary. (Alternative: vendor the
package under `vendor/`, which `AllowedPrefixes` permits — `language_ban_gate.nim:58-60` — at
the cost of a THIRD_PARTY origin declaration and license-scan coverage.)

### 3.2 Candidates compared (at least two; the ADR already rejects the others)

| candidate | license | size | determinism | verdict |
|---|---|---|---|---|
| **`franc-min` 6.2.0** | MIT (allowlisted) | ~55 KB tar / 103 KB model | trigram distance, no RNG — deterministic | **RECOMMENDED** |
| fastText `lid.176.ftz` | code MIT, **model CC-BY-SA 3.0** | ~0.9 MB model + native binary | deterministic | **REJECTED** — model ShareAlike; not allowlisted; contamination risk (`ADR-0050 §c.2`) |
| CLD3 / `lingua` (neural) | Apache/MIT code, large weights | 50-100 MB | deterministic but heavy | **REJECTED** — Zero-Footprint + "no per-run model download" (`ADR-0050 §c.2`) |
| Python `langdetect` | Apache-2.0 | small | non-deterministic without a pinned seed | **REJECTED** — RNG-dependent answer under a blocking verdict (`ADR-0050 §c.2`) |
| `whatlang` | MIT (Rust crate) | small binary | deterministic | **REJECTED** — `.rs` only under `src/frontend/rust/` or `tests/fixtures/rust/` (`language_ban_gate.nim:76-78`) |

Trade-off accepted: `franc-min` is a trigram detector, weaker on short strings and close Latin
pairs (NL/DA, ES/PT). The compensating mechanism is UNKNOWN, not a guess — short or `und`
inputs block (`ADR-0050 §c.3`; `english_only_policy.md:204-226`). That is the correct direction
for a fail-closed gate.

---

## 4. Labeled acceptance corpus + negative controls

### 4.1 Corpus

- `tests/fixtures/english_only/nlid_acceptance_corpus.json` — entries
  `{id, criterion: "script"|"nlid", label: "en"|"non-en"|"ambiguous", text}`.
- `tests/fixtures/english_only/nlid_acceptance_corpus.inventory.json` — sha256 of the corpus,
  label counts, and the expected verdict per entry.
- Stored with `\uXXXX` escapes so the corpus does **not** itself add disallowed code points to
  the judged tree under today's `script-scan`; it depends on the escape gap this change closes
  (ADR-0050 §c.1). Both files are `tests/**` ORIGINAL (`source-origin.yml:37`), PRODUCT,
  ordinary.

Coverage: English (en -> PASS), French/Spanish/German prose (non-en -> FAIL), Korean/Japanese
(script -> FAIL, and once decoded nlid -> FAIL), and short/`und` strings (ambiguous -> UNKNOWN).
The inventory pins the count so a silently-deleted fixture fails.

### 4.2 The four required negative controls (test-level, no network)

These are executable fixtures in `tests/ci/` (extending `tests/ci/test_publication_gate_tools.nim`,
which already builds the evaluators with the workflow's exact flags —
`test_publication_gate_tools.nim:38-46`).

| id | scenario | expected | where it is pinned |
|---|---|---|---|
| **NEG-SKIP-01** | a landing venue where the `nlid` sub-job result is `skipped` (or the dimension is absent) | `publication_report` -> **UNKNOWN**, never PASS | aggregator fold `:171-183`; assert `verdict == "UNKNOWN"` and `unresolvedUnknownCount > 0` |
| **NEG-LATIN-01** | a `--mode diff`/`tree` run whose decoded content is plain French prose (Latin Script, so the Script detector passes) | NLID -> **FAIL** (`nonEnglish > 0`) | NLID runner fixture; assert `verdict == "FAIL"` and a `findings[]` entry with `detected != "en"` |
| **FP-BLOCK-01** | a diff adding legitimate English prose whose individual lines include a heading, an inline-code-dominated line, and a short fragment (the measured `fra`/`nld`/`tgl` false positives) | NLID -> **PASS** (`nonEnglish == 0`) because consecutive prose lines are judged as one block | `tests/ci/test_nlid_classify.nim` block-builder cases + end-to-end diff fixture; assert no `findings[]` and `verdict == "PASS"` |
| **FP-HEX-01** | a diff adding a pure 64-character lowercase hexadecimal anchor in a `.txt` file (re-anchored `data/expected_*.txt` digests) | NLID -> **PASS** (`nonEnglish == 0`) because an unspaced 32+ character hex digest is a data token, not prose | `tests/ci/test_nlid_classify.nim` block-builder cases; assert the hash block is absent and hex-like words inside prose are still prose |
| **NEG-ESCAPE-01** | added (or tree) content containing the ASCII bytes `\uD55C\uAE00` | decode -> Hangul -> **FAIL** (`disallowedScript > 0`, `postDecode == true`) | decode unit + Script scan; assert `verdict == "FAIL"` and a `violations[]` entry with `postDecode == true` |
| **clean canary PASS** | an all-ASCII English added line / all-English tree slice | **PASS** (`violations == 0`, `unknowns == 0`) | assert `verdict == "PASS"` |

Additional test-pinned invariants: **UNKNOWN outranks FAIL** (a run with one UNKNOWN and one
violation yields UNKNOWN); a migration baseline **increase** FAILs and a **decrease** PASSes;
a missing baseline in migration is UNKNOWN; a present baseline in strict is UNKNOWN; a NLID
report bound to a foreign commit is a BLOCKER while a report with no binding is UNKNOWN.

### 4.3 Acceptance (live, merge queue) — from the issue

- A real PR adding Korean is blocked; a real PR adding French prose is blocked; an
  escaped-Korean PR is blocked; a skipped-dimension run reports UNKNOWN; a clean canary lands.
- The final report binds commit/tree/policy sha256 and lists **seven** dimensions (six existing
  plus NLID).
- `gh api repos/Archright/Axiom/rulesets/27097366` still shows **7 contexts**
  (admission-check, bsec-integrity, debt-registry-gate, generation-acceptance,
  axiom-operational-slice, publication-integrity, readiness-verdict — measured) and
  `bypass_actors: []` (measured).

---

## 5. Landing classes (verified from config) and atomic sequencing

### 5.1 Two different "trust surfaces" — measured, not assumed

There are two independent definitions, and they matter differently (`tools/ci/trust_surface_divergence.nim:9-23`):

- **"App-17"** = `config/policy/trust_surface_manifest.json` — **17 exact paths**, blob-compared
  **out of repo** by the independent App (`axiom-admission-verifier`, id 5795152) against
  `B_mg`. Any byte change -> App denies `admission-check` -> the PR cannot merge without the
  audited break-glass lane (MUST-T2) and an explicit epoch rotation
  (`docs/agents/ci_epoch_cutover.md`; AGENTS.md §2.5). When this section was
  first written, the trust surface manifest held seventeen paths. The current
  policy on 2026-12-04 has sixteen manifest paths and thirty-seven trust
  surface entries, and the required context count is six after the ADR-0052
  change on 2026-12-03. Read the manifest files for the live values; this note
  only keeps the history straight.
- **"surface-38"** = `config/policy/merge_admission.json` `trustSurface` — **38 entries**,
  denied by the in-repo `ax merge` predicate (`TRUST_SURFACE_MODIFIED`) -> auto-merge is
  denied -> MUST-T2 manual merge. A manual merge still **transits the merge queue**
  (MUST-T2a `gh pr merge --merge`), but is **not auto-armed** and needs **no epoch**. Measured:
  `trustSurface.Count == 38`, with `publication-integrity.yml` at `:95`, `script-scan-policy.yml`
  at `:99`, `publication_report.nim` at `:110`, `publication_script_eval.nim` at `:111`,
  `publication_yaml.nim` at `:103`.

`repository_surface.json` is a **third, orthogonal** classifier (PRODUCT/CONTROLLED/FROZEN),
enforced in-repo by `tools/surface_guard.nim`. `defaultClass` is PRODUCT (`:332`), so
`tools/ci/**`, `compliance/**`, `tests/**` (except a short CONTROLLED list), `docs/**`, and
`data/**` are PRODUCT (MODIFY = PASS) unless listed. `.github/**` is FROZEN (`:324`) but
`publication-integrity.yml` is narrowed to CONTROLLED by the `publication-venue-split`
frozenException (`:407-410`, path map `:528`).

### 5.2 Per-file landing class

| touched file | repository_surface | surface-38? | App-17? | effective lane |
|---|---|---|---|---|
| `.github/workflows/publication-integrity.yml` | CONTROLLED (frozenException `publication-venue-split`) | **yes** (`:95`) | **yes** (manifest `:15`) | **App-17 break-glass + epoch rotation** (admission-check denied out of repo) |
| `tools/ci/publication_script_eval.nim` | PRODUCT (default) | **yes** (`:111`) | no | **surface-38**: MUST-T2 manual merge, queue-transiting, **no epoch** |
| `tools/ci/publication_report.nim` | PRODUCT (default) | **yes** (`:110`) | no | surface-38: MUST-T2 manual merge, no epoch |
| `tools/ci/publication_yaml.nim` (only if the subset parser must change) | PRODUCT (default) | **yes** (`:103`) | no | surface-38: MUST-T2, no epoch |
| `compliance/policy/script-scan-policy.yml` | PRODUCT (default; `compliance/**` is not FROZEN) | **yes** (`:99`) | no | surface-38: MUST-T2 manual merge, no epoch |
| `config/policy/merge_admission.json` (only if a **new** evaluator/baseline path is registered) | CONTROLLED (frozenException `app-trust-mirror`) | yes | **yes** (manifest `:18`) | **App-17 break-glass + epoch** |
| `config/policy/trust_surface_manifest.json` (only if a new path is added) | CONTROLLED (`app-trust-mirror`) | yes | **yes** (manifest `:19`) | App-17 break-glass + epoch |
| `data/english_only/nlid_baseline.json` (new) | PRODUCT (`data/**`) | no | no | ordinary; **recommend registering it** once load-bearing (App-17 + epoch) |
| `tests/fixtures/english_only/*.json` (new) | PRODUCT (`tests/**`) | no | no | ordinary |
| `tests/ci/test_publication_gate_tools.nim` | PRODUCT (`tests/**`) | no | no | ordinary |
| `docs/spec/359_nlid_gate_design.md`, `publication_integrity_gate.md`, `english_only_policy.md` | PRODUCT (`docs/**`) | no | no | ordinary |

**Key consequence the issue framing understates:** the evaluator and policy are **not**
ordinary queue-auto-merge files — they are **surface-38**, so even a pure evaluator/policy PR
is `TRUST_SURFACE_MODIFIED` and lands by a **single manual merge that transits the queue**
(MUST-T2), not by auto-arm. It requires **no epoch**, unlike the workflow.

**Design choice that keeps the App-17 footprint to one file:** fold NLID into the
**existing** `publication_script_eval.nim` binary behind `--dimension nlid`, and extend the
**existing** `publication_report.nim`. Do **not** add a new `publication_nlid_eval.nim`: a new
evaluator path would have to be registered in `merge_admission.json` (surface-38) **and** the
ghost-authority leg of `proof_unit_consistency_gate.nim` verifies every `trustSurface` path
exists (`proof_unit_consistency_gate.nim:567-600`), which would pull `merge_admission.json`
(the App-17 file) into the change. Reusing registered paths means the **only App-17 edit is the
workflow**.

### 5.3 The coupling that forbids a naive two-PR split

`publication_report.nim` derives the landing-required set from the full `Dimensions` constant
(`:77-82`). Two hidden traps if the change is split naively:

- Add `nlid` to `Dimensions` first (evaluator PR) while the workflow has no `nlid` job -> every
  landing sees a required-but-missing dimension -> UNKNOWN -> **deadlock** (`:171-183`).
- Add the `nlid` job to the workflow first while the old aggregator has no `nlid` in
  `Dimensions` -> the old aggregator sees an `nlid` report present for a non-required dimension
  -> gating drift -> UNKNOWN -> **deadlock** (`:249-252`).

So the **required-set** change (aggregator) and the **job-set** change (workflow) are one
logical switch. It must be made atomic across lanes.

### 5.4 Recommended atomic sequencing

Follow the v1.20.0 / ADR-0044 precedent: a new dimension is activated as **one coherent
generation**, with an explicit activation flag so the surface-38 groundwork can land inert
before the break-glass switch.

- **Stage A — surface-38 groundwork (MUST-T2 manual merge; no epoch; inert).**
  One PR touching `publication_script_eval.nim`, `publication_report.nim` (if needed
  `publication_yaml.nim`), `script-scan-policy.yml`, the new fixtures/baseline, and this
  design doc. It adds `--dimension nlid`, the decode pass, `--mode tree`, and a
  **`--require-nlid` activation flag (default off)** to the aggregator. With the flag off the
  landing verdict is byte-identical to today's six-dimension judgment — nothing observable
  changes, so no epoch is needed. Tests (NEG-SKIP-01, NEG-LATIN-01, NEG-ESCAPE-01, clean
  canary, UNKNOWN>FAIL) land here.
- **Stage B — App-17 break-glass + epoch rotation (the activation).** One PR touching only the
  workflow: add the `nlid` sub-job (now at preflight and landing; the preflight required
  set contains `nlid`), pass the nlid job and report arguments together with the
  activation flag `--require-nlid`, and pin the NLID runner/model/entities tarballs by
  sha256 (mirroring `:699-708`). Because this edits the App-17 workflow, the App denies
  `admission-check`; it lands through the audited MUST-T2 break-glass lane **and** an
  explicit CI Epoch Cutover
  (`docs/agents/ci_epoch_cutover.md` steps 1-10). The switch (`--require-nlid`) lands in
  the *same* App-17 PR as the job, so the required-set and job-set flip together —
  atomic, no deadlock, coherent generation.
- **Stage C — optional hardening.** Register `data/english_only/nlid_baseline.json` in
  `trustSurface` (and the App manifest) so the verdict-input baseline is not silently editable
  — an App-17 + epoch act of its own (deferred; declared a residual until done).

`--require-nlid` is a closed boolean and the *only* thing that turns the seventh dimension on;
it is supplied solely by the workflow. This is the seam that lets Stage A be a cheap, inert,
no-epoch surface-38 merge and confines the epoch to Stage B.

If the Architect prefers a single PR, the same three files can land in **one** break-glass +
epoch act (the ADR-0044 shape) — but the epoch and App-17 denial then cover the evaluator and
policy too. The staged form is smaller per review and keeps the epoch scoped to the workflow.

The ruleset is **not** touched: `gh api repos/Archright/Axiom/rulesets/27097366` shows the same
seven contexts and `bypass_actors: []` before and after (§4.3).

---

## 6. Open questions for the architect

> **Resolved in PR-1:** decisions 1-5 (§0). In particular Q1 (split) is PR-1 groundwork +
> PR-2 activation, Q3 (assets) is decision 2 (declared out-of-scope, no OCR), and Q7
> (baseline origin) is decision 3 (`originCommit` + content-digest multiset). Q2, Q4, Q5,
> Q6, and Q8 remain open.

1. **Single break-glass PR vs. Stage A/B split.** Both satisfy §2.5. The split confines the
   epoch to the workflow but adds the `--require-nlid` seam; the single PR is the ADR-0044
   shape. Which does the Architect prefer for review granularity?
2. **`data/i18n/ko.json` under English-only.** English-only's `koreanLocaleAssets` counter is a
   terminal criterion (`english_only_policy.md:159-175`), so `UNKNOWN=0`/`nonEnglish=0` cannot
   be claimed while it exists (ADR-0050 §b returned this as an open product decision). Is the
   Korean locale retired, and at which release boundary / epoch? This design keeps it as an
   exact-path `script-scan` exemption and does **not** touch it.
3. **Asset review / OCR path for images and PDFs (UNKNOWN=0 prerequisite).** The issue makes
   "asset review or OCR" a prerequisite for `UNKNOWN=0`. Options: (a) declare images/PDF as
   out-of-scope non-prose (documented limitation, `UNKNOWN=0` claim then excludes them); (b) a
   pinned OCR tool (e.g. Tesseract, license/size to measure) run per-asset with human review.
   (a) is Zero-Footprint and license-clean but narrows the claim; (b) widens coverage at
   cost/binary size. Which does the terminal-state claim require? This design defaults to (a)
   and records it as a limitation.
4. **Conversation surface (PR/issue/commit text).** `english_only_policy.md:53-63` delegates
   this to the contributor contract (#373); no tree scan reads it. Confirm it stays a
   limitation and is not pulled into this dimension.
5. **`koreanLocaleAssets` and non-prose string data.** Should NLID judge JSON string values
   (which the current gate treats as machine data, `english_only_policy.md:51-55`) as prose,
   and does that interact with the Korean-locale counter?
6. **Confidence floor and minimum length values.** `franc` trades accuracy for UNKNOWN; the
   exact floor (`0.90` proposed) and minimum length (`40` chars proposed) determine the
   UNKNOWN rate and must be chosen against the acceptance corpus. Ratify the numbers.
7. **Baseline origin (`originCommit`).** Which commit freezes the migration baseline, and does
   the baseline move only via reviewed policy change (`english_only_policy.md:113-118`)?
8. **Model pin re-measurement.** ADR-0050 §c.1 digests are measurements, "not pins until the
   policy file carries them." Confirm the implementation re-measures and binds them (including
   the Node runtime sha256 and the WHATWG `entities.json` sha256), and whether to add the
   NLID runner to `THIRD-PARTY-NOTICES.md` / `license-attribution.yml`.

