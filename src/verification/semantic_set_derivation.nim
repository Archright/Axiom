import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

## semantic_set_derivation.nim — the SINGLE derivation authority for the
## judgment key's semantic set (contract component ⑤, scheme v3).
##
## Core formula (docs/spec/test_judgment_cas_contract.md §4 v1.0.3):
##
##   S = TreeUniverse(R) − N
##   검증(포함-증인): W ⊆ S ∧ W ∩ N = ∅   ← 위반 = 도출 FAIL
##   분할 검증: S ∪ N == TreeUniverse (각 경로가 정확히 한쪽에만)
##
## R is the TESTED tree (the probe anchor OID). The former admission workflow
## handed it over via AXIOM_JUDGMENT_CAS_TESTED_TREE_OID; that path is
## HISTORICAL/RETIRED — no live workflow exports the variable now. The
## derivation below is unchanged (callers still supply R explicitly).
## TreeUniverse(R) is the full
## recursive git ls-tree of R; N is the single certified no-effect exclusion
## table (absorbing src/gate/proof_unit_catalog.nim CertifiedNoEffect
## Prefixes/Extensions/RootNames + the impact_closure_selector
## isCertifiedNoEffect carve-outs, one table); S is everything else.
##
## Normalization (contract §4.1 — user-corrected, non-negotiable):
##   1. LOSSLESS ELEMENTS: no `path:sha256` line format (a newline in a path
##      would be ambiguous). The canonical element is the RAW
##      `git ls-tree -r -z <testedTree>` NUL record —
##      `<mode> <type> <oid>\t<path>` — so the file type (blob/tree/commit,
##      including symlinks 120000 and gitlinks 160000) and the mode
##      (100644/100755/120000/160000) are bound to the path by construction.
##      Sorting is byte order over the whole record (LC_ALL=C semantics —
##      Nim's system.cmp on strings is memcmp order, locale-free). The set
##      digest is sha256 over the sorted NUL-terminated record stream.
##   2. GIT-OBJECT DERIVATION: file content identity comes ONLY from the
##      ls-tree blob OIDs (the git object store). The working directory is
##      never read by this module. A tree-outside input that wants to affect
##      the key must bind through another key member (env/recipe/toolchain —
##      they exist) or the derivation refuses (fail-closed).
##   3. RELATIVE COMPLETENESS: W ⊆ S proves only "no KNOWN input is
##      excluded". The exclusion table's every rule carries its no-effect
##      ground (무영향 근거, mandatory non-empty), the partition check is
##      machine-asserted (S ∪ N == universe, no overlap, no gap), and the
##      residual risks (dynamic paths, undiscovered inputs) are REGISTERED —
##      in this header and the contract — never claimed deleted.
##
## The probe anchor (b-probe-tree, 4 propositions — contract §4.1):
##   p1 해석 가능  — the tree OID must resolve in the CALLER's git object
##                  store (probeTreeResolvable / the ls-tree itself).
##   p2 키 비참여  — the OID never enters the key: the closure carries the
##                  S digest, not the tree OID (structural — the type is the
##                  contract; see judgment_cas.JudgmentClosure).
##   p3 provenance 일치 — the plan's decision file records the probe OID it
##                  derived from; the attest stage cross-checks it against
##                  the CURRENT probe OID (one admission run = one tree).
##   p4 검증 불가 → EXECUTED — an unresolvable/malformed probe is never a
##                  REUSED basis: the derivation errs and the plan falls
##                  back to the original execution (judgment_cas).
##
## Residual risk register (relative completeness — deletions are NOT claimed):
##   RR-1 staticRead through a computed path whose site is not in
##        ComputedStaticReadSites (a new dynamic compile-time read would be
##        invisible). Drift guard: tests/unit/test_judgment_set_derivation.nim
##        T6 re-scans the tree and fails when a site/target is undeclared.
##   RR-2 runtime file reads outside the declared witness set W (a test
##        binary reading an excluded-class file at RUN time). W is the
##        declared known-input set; unknown runtime reads are not proven
##        no-effect — they are carried as risk, not certainty.
##   RR-3 generated files (src/generated/**) are tree members of S — a build
##        that regenerates them without a commit changes nothing here
##        (ls-tree sees committed bytes only), but an uncommitted regeneration
##        diverges workdir from tree; the other closure members (①–④, ⑥–⑨)
##        measure the workdir and would advance instead.
##   RR-4 submodules (gitlink 160000) are single elements — their own trees
##        are NOT recursed (git ls-tree -r stops at gitlinks); a mutated
##        submodule CONTENT at the same OID-sha is invisible (the recorded
##        sha is the gitlink's pinned commit, which is the correct identity).

import std/[algorithm, json, osproc, streams, strutils]
import core/axiom_pragmas
import core/crypto/hash_kernel
import core/deterministic_cas_key
import core/results
import verification/canonical_json
import verification/obligation/golden_fixture_ir
import verification/verification_subject

axiomIoBoundary()

# ---------------------------------------------------------------------------
# The single exclusion table N — absorbed, with mandatory no-effect grounds
# ---------------------------------------------------------------------------

type
  NoEffectRule* = object
    ## One exclusion rule + its mandatory no-effect ground (무영향 근거).
    ## An empty ground is a contract violation of this module (asserted by
    ## validateExclusionTable, called on every derivation).
    pattern*: string
    ground*: string

const NoEffectPrefixRules*: array[6, NoEffectRule] = [
  NoEffectRule(pattern: ".github/",
    ground: "workflow topology metadata — consumed by the GitHub Actions " &
      "runner, never compiled into or executed by the judged test binaries " &
      "(absorbed: proof_unit_catalog.CertifiedNoEffectPrefixes)"),
  NoEffectRule(pattern: ".githooks/",
    ground: "local enforcement hook installers — developer-machine " &
      "convenience, not a verification input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectPrefixes)"),
  NoEffectRule(pattern: ".opencode/",
    ground: "agent session configuration — tooling workspace state " &
      "(absorbed: proof_unit_catalog.CertifiedNoEffectPrefixes)"),
  NoEffectRule(pattern: ".axiom/",
    ground: "local staging/cache root — regenerated runtime state, no " &
      "source identity (absorbed: proof_unit_catalog.CertifiedNoEffectPrefixes)"),
  NoEffectRule(pattern: ".config/",
    ground: "editor/tool configuration — machine-local preference " &
      "(absorbed: proof_unit_catalog.CertifiedNoEffectPrefixes)"),
  NoEffectRule(pattern: ".cursorrules",
    ground: "editor rules file — machine-local preference (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectPrefixes)")]

const NoEffectExtensionRules*: array[16, NoEffectRule] = [
  # docs/evidence key-invariance rides on THIS .md rule alone (there is no
  # docs/evidence prefix rule): a non-.md artifact under docs/evidence/ (e.g.
  # a future .json) default-includes (S) and ADVANCES the judgment key.
  NoEffectRule(pattern: ".md",
    ground: "prose documents — EXCEPT the normative faces and computed " &
      "staticRead targets carved out below (docs/spec, docs/agents, " &
      "config/templates, AGENTS.md): non-normative " &
      "documentation bytes cannot change a compiled binary or a test " &
      "execution (absorbed: proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".png",
    ground: "image asset — never a compile or test input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".svg",
    ground: "image asset — never a compile or test input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".jpg",
    ground: "image asset — never a compile or test input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".jpeg",
    ground: "image asset — never a compile or test input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".gif",
    ground: "image asset — never a compile or test input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".ico",
    ground: "image asset — never a compile or test input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".webp",
    ground: "image asset — never a compile or test input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".lock",
    ground: "dependency lockfile class — nimble.lock is carved out below " &
      "(it IS a recipe member ⑦); other .lock files are package-manager " &
      "state, not verification inputs (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".nix",
    ground: "environment declaration — machine provisioning, not a " &
      "verification input (absorbed: proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".dockerignore",
    ground: "container build metadata — image packaging only (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".gitignore",
    ground: "VCS filter metadata — affects git plumbing, not compilation " &
      "or test semantics (absorbed: proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".gitattributes",
    ground: "VCS attribute metadata — LFS/plumbing only (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".editorconfig",
    ground: "editor formatting preference — no compile or test effect " &
      "(absorbed: proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".envrc",
    ground: "direnv environment file — machine-local shell environment, " &
      "never a verification input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectExtensions)"),
  NoEffectRule(pattern: ".git",
    ground: "git metadata suffix (e.g. packed refs) — VCS plumbing, not a " &
      "verification input (absorbed: proof_unit_catalog.CertifiedNoEffectExtensions)")]

const NoEffectRootNameRules*: array[3, NoEffectRule] = [
  NoEffectRule(pattern: "license",
    ground: "legal text at repo root — never a verification input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectRootNames)"),
  NoEffectRule(pattern: "copying",
    ground: "legal text at repo root — never a verification input (absorbed: " &
      "proof_unit_catalog.CertifiedNoEffectRootNames)"),
  NoEffectRule(pattern: "readme",
    ground: "orientation prose at repo root — never a verification input " &
      "(absorbed: proof_unit_catalog.CertifiedNoEffectRootNames)")]

const NormativePrefixes*: array[4, string] = [
  "docs/spec/",
  "docs/agents/",
  "config/policy/",
  "config/templates/"]

const NormativeExactPaths*: array[2, string] = [
  "AGENTS.md",
  "nimble.lock"]

func normativeGround*(path: string): string {.raises: [].} =
  ## The mandatory ground each carve-out carries (why the path can NEVER be
  ## excluded — the W∩N=∅ enforcement makes an accidental widening here a
  ## derivation failure instead of a silent blind spot).
  for p in NormativePrefixes:
    if path.startsWith(p):
      # case-converted: p
      let ground =
        if p == "docs/spec/":
          "normative contract face — proof_unit_consistency_gate scan root " &
          "and computed staticRead target face (spec_binding_macro): " &
          "배제 금지 (contract v1.0.3 §4.1)"
        elif p == "docs/agents/":
          "normative agent-constitution face — embedded via " &
          "src/policy/embedded_agents_docs.nim and a gate scan root: 배제 금지"
        elif p == "config/policy/":
          "policy threshold/state SSOT face — policy bytes are verifier " &
          "semantics: 배제 금지"
        elif p == "config/templates/":
          "computed staticRead targets (subagent_orchestrator plan " &
          "templates compiled into the binary): 배제 금지"
        else: ""
      return ground
  for p in NormativeExactPaths:
    if path == p:
      # case-converted: p
      let ground =
        if p == "AGENTS.md":
          "constitution SSOT — embedded at compile time via " &
          "src/policy/embedded_agents_docs.nim: 배제 금지"
        elif p == "nimble.lock":
          "judgment recipe member ⑦ — the .lock exclusion class must not " &
          "swallow a known input (W∩N=∅): 배제 금지"
        else: ""
      return ground

func isNormativePath*(path: string): bool {.raises: [].} =
  ## True when the path is a normative face / known-input carve-out — it can
  ## never be classified into N (배제 금지).
  normativeGround(path).len > 0

func isCertifiedNoEffectPath*(path: string): bool {.raises: [].} =
  ## The single N-table predicate — absorbed from
  ## src/gate/proof_unit_catalog.nim (CertifiedNoEffectPrefixes/Extensions/
  ## RootNames) + the impact_closure_selector.isCertifiedNoEffect carve-outs
  ## (docs/agents/**), with the normative faces
  ## forced-semantic FIRST (배제 금지). One table, one authority — this module.
  if isNormativePath(path):
    return false
  for rule in NoEffectPrefixRules:
    if path.startsWith(rule.pattern):
      return true
  let lower = path.toLowerAscii()
  for rule in NoEffectExtensionRules:
    if lower.endsWith(rule.pattern):
      return true
  if lower in ["license", "copying", "readme"]:
    return true
  false

# ---------------------------------------------------------------------------
# Computed staticRead declarations — the k12 blind-spot closure (T6 guard)
# ---------------------------------------------------------------------------

const ComputedStaticReadTargets*: array[27, string] = [
  "AGENTS.md",
  "axiom.nimble",
  "config/gates.manifest.toml",
  "config/gates.waiver.toml",
  "config/policy/contract_layer.schema.json",
  "config/policy/examples_allowlist_anchor.json",
  "config/policy/examples_budget_drift_info.json",
  "config/policy/examples_evidence_envelope.json",
  "config/policy/policy_dispositions.json",
  "config/policy/policy_layer.schema.json",
  "config/templates/bad_plan_missing_stage.md",
  "config/templates/bad_plan_no_tasks.md",
  "config/templates/good_plan.md",
  "data/command_policy.json",
  "data/feature_manifest.json",
  "data/policy_manifest.json",
  "data/stateless_whitelist.json",
  "docs/agents/architecture.md",
  "docs/agents/rules_workflow.md",
  "docs/spec/spec_registry.json",
  "docs/spec/three_tier_contract_architecture.md",
  "lean-toolchain",
  "proofs/lean-toolchain",
  "proofs/proof_witness.json",
  "src/core/domain_layout.json",
  "src/gate/manifest.d/_index.json",
  "tools/ci/nim_theater_allowlist.json"]
  ## The resolved repo-relative targets of every LITERAL (or statically
  ## pattern-resolvable) `staticRead` in the tree — the compile-input face.
  ## These are forced-semantic inputs of the key: a byte change to any of
  ## them must advance the key (T3) — the k12 blind spot of a pure
  ## no-effect-class digest. (merge_cli.nim is NOT here: its
  ## staticRead(currentSourcePath()) is a computed site, declared in SITES.)
  ## Drift guard: T6 asserts the tree's literal staticRead population never
  ## exceeds this declaration.

const ComputedStaticReadSites*: array[25, string] = [
  "src/cli/merge_cli.nim",
  "src/cli/version.nim",
  "src/core/audit/theater_linter.nim",
  "src/core/context/run_context.nim",
  "src/core/contracts/spec_binding_macro.nim",
  "src/core/registry_macro.nim",
  "src/core/release/version_derive.nim",
  "src/core/test_support/feature_macro.nim",
  "src/core/trusted/architecture_invariants.nim",
  "src/core/trusted/axiom_import_sandbox.nim",
  "src/core/trusted/axiom_pragmas_macros.nim",
  "src/core/trusted/compile_time_manifest.nim",
  "src/core/trusted/compile_time_source_scanner.nim",
  "src/core/trusted/effect_inference_engine.nim",
  "src/core/trusted/layer_enforcement.nim",
  "src/core/trusted/test_quality_guard.nim",
  "src/core/verified_axioms/axiom_catalog_validator.nim",
  "src/gate/all_gate_runners.nim",
  "src/gate/runners/anti_theater_gate.nim",
  "src/gate/runners/external_cli_smoke.nim",
  "src/gate/static_gate_scanner.nim",
  "src/verification/obligation/canonical_verification.nim",
  "tests/cli/test_ax_help.nim",
  "tests/unit/test_const_context_path_type_quirk.nim",
  "tools/refactor/tcb_pbt_generator.nim"]
  ## Files hosting COMPUTED staticRead calls (the target is built from
  ## currentSourcePath()/caller arguments and is not statically
  ## enumerable here). T6 fails when the tree grows a computed site that is
  ## not declared. The scanned-source targets of these sites (.nim module
  ## bytes) are tree members of S by class — no exclusion applies.

func validateExclusionTable*: string {.raises: [].} =
  ## "" = the declared tables are self-consistent; otherwise the reason.
  ## (a) every rule carries a non-empty ground (무영향 근거 필수),
  ## (b) no computed staticRead target is excluded by the table (the k12
  ##     guard is structural, not aspirational),
  ## (c) the declarations are sorted + duplicate-free (determinism).
  for rule in NoEffectPrefixRules:
    if rule.ground.len == 0:
      return "semantic_set_derivation: exclusion rule '" & rule.pattern &
        "' carries no no-effect ground (fail-closed)"
  for rule in NoEffectExtensionRules:
    if rule.ground.len == 0:
      return "semantic_set_derivation: exclusion rule '" & rule.pattern &
        "' carries no no-effect ground (fail-closed)"
  for rule in NoEffectRootNameRules:
    if rule.ground.len == 0:
      return "semantic_set_derivation: exclusion rule '" & rule.pattern &
        "' carries no no-effect ground (fail-closed)"
  var last = ""
  for t in ComputedStaticReadTargets:
    if isCertifiedNoEffectPath(t):
      return "semantic_set_derivation: computed staticRead target '" & t &
        "' is excluded by the no-effect table — the k12 guard is violated (fail-closed)"
    if t == last or (last.len > 0 and t < last):
      return "semantic_set_derivation: ComputedStaticReadTargets not sorted/deduped at '" &
        t & "' (fail-closed)"
    last = t
  last = ""
  for s in ComputedStaticReadSites:
    if s == last or (last.len > 0 and s < last):
      return "semantic_set_derivation: ComputedStaticReadSites not sorted/deduped at '" &
        s & "' (fail-closed)"
    last = s
  ""

# ---------------------------------------------------------------------------
# Pure core — canonical elements, classification, partition, digest
# ---------------------------------------------------------------------------

type
  TreeElement* = object
    ## One canonical element of TreeUniverse(R) — the RAW ls-tree record
    ## parts (lossless: type + mode + oid + git-original path).
    mode*: string   ## "100644" | "100755" | "120000" | "160000" ("040000" tree)
    kind*: string   ## "blob" | "tree" | "commit"
    oid*: string    ## 40-hex git object name
    path*: string   ## the git-original path (verbatim, -z unquoted)

func elementRecord*(e: TreeElement): string {.raises: [].} =
  ## The canonical record bytes — exactly what `git ls-tree` emits (minus
  ## the NUL): `<mode> <type> <oid>\t<path>`.
  e.mode & " " & e.kind & " " & e.oid & "\t" & e.path

func parseLsTreeZ*(output: string): Result[seq[TreeElement], string] {.
    raises: [].} =
  ## Parse the raw `git ls-tree -r -z` byte stream into canonical elements.
  ## Fail-closed: a malformed record (bad mode/type/oid, empty path, DUPLICATE
  ## path) is an error, never a skipped line — the universe must be complete
  ## for the partition to mean anything.
  var elements: seq[TreeElement] = @[]
  var seen: seq[string] = @[]
  var start = 0
  var i = 0
  while i <= output.len:
    if i == output.len or output[i] == '\0':
      let record = output[start ..< i]
      start = i + 1
      if record.len == 0:
        if i == output.len:
          break
        return err("semantic_set_derivation: empty ls-tree record (fail-closed)")
      let tab = record.find('\t')
      if tab < 0:
        return err("semantic_set_derivation: ls-tree record has no meta/path tab: '" &
          record & "' (fail-closed)")
      let meta = record[0 ..< tab].split(' ')
      if meta.len != 3:
        return err("semantic_set_derivation: ls-tree meta is not 3 fields: '" &
          record & "' (fail-closed)")
      if meta[0] notin ["100644", "100755", "120000", "160000", "040000"]:
        return err("semantic_set_derivation: ls-tree mode '" & meta[0] &
          "' unknown (fail-closed)")
      if meta[1] notin ["blob", "tree", "commit"]:
        return err("semantic_set_derivation: ls-tree type '" & meta[1] &
          "' unknown (fail-closed)")
      if meta[2].len != 40:
        return err("semantic_set_derivation: ls-tree oid is not 40 hex: '" &
          record & "' (fail-closed)")
      for c in meta[2]:
        if c notin {'0'..'9', 'a'..'f'}:
          return err("semantic_set_derivation: ls-tree oid is not lowercase hex: '" &
            record & "' (fail-closed)")
      let path = record[tab + 1 .. ^1]
      if path.len == 0:
        return err("semantic_set_derivation: ls-tree record has an empty path (fail-closed)")
      if path.startsWith('/'):
        return err("semantic_set_derivation: ls-tree path is absolute: '" &
          path & "' (fail-closed)")
      for p in seen:
        if p == path:
          return err("semantic_set_derivation: duplicate tree path '" & path &
            "' (fail-closed)")
      seen.add(path)
      elements.add(TreeElement(mode: meta[0], kind: meta[1], oid: meta[2],
        path: path))
    inc i
  ok(elements)

func classifyPath*(path: string): string {.raises: [].} =
  ## "semantic" | "excluded" — the partition of one path. Normative faces are
  ## semantic by fiat (배제 금지); everything the absorbed N-table matches is
  ## excluded; the rest is semantic (default-include).
  if isCertifiedNoEffectPath(path): "excluded" else: "semantic"

func semanticDigestFromRecords*(elements: seq[TreeElement]): string {.
    raises: [].} =
  ## sha256 over the sorted NUL-terminated ls-tree record stream of the
  ## SEMANTIC members (S). Sorting is whole-record byte order (LC_ALL=C
  ## semantics); NUL termination preserves the record boundary — the lossless
  ## canonical serialization (contract §4.1 normalization 1).
  var records: seq[string] = @[]
  for e in elements:
    records.add(elementRecord(e))
  records.sort()
  var stream = ""
  for r in records:
    stream.add(r)
    stream.add('\0')
  sha256Hex(stream)

# ---------------------------------------------------------------------------
# I/O boundary — git-object-only derivation (fail-closed)
# ---------------------------------------------------------------------------

func isHexLen*(s: string; n: int): bool {.raises: [].} =
  if s.len != n:
    return false
  for c in s:
    if c notin {'0'..'9', 'a'..'f'}:
      return false
  true

proc runGitOrErr*(repoRoot: string; args: string): Result[string, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## One git subprocess, RAW byte capture — argv-spawned (`startProcess`, no
  ## shell), stdout/stderr merged into one stream, exit code fail-closed.
  ## `args` is a whitespace-tokenized command line; both call sites validate
  ## the tree OID as 40-hex BEFORE this proc ever sees it, so tokenization is
  ## injective. stdlib `execCmdEx` is line-oriented (readLine + an
  ## unconditional `"\n"` re-append) and fabricates a trailing newline after
  ## the `-z` NUL stream — fatal for the lossless record encoding (docs/spec/
  ## nim_2_2_10_stdlib_quirks.md Q-012). Text git commands are unaffected,
  ## but this boundary is raw for EVERY call — one capture semantics, no
  ## mixed modes.
  var argv: seq[string] = @[]
  for tok in args.split(' '):
    if tok.len > 0:
      argv.add(tok)
  var p: Process
  try:
    p = startProcess("git", workingDir = repoRoot, args = argv,
      options = {poUsePath, poStdErrToStdOut})
  except CatchableError as e:
    return err("semantic_set_derivation: git spawn failed (fail-closed): " & e.msg)
  var outp = ""
  try:
    outp = p.outputStream.readAll()
  except CatchableError as e:
    try: p.close()
    except CatchableError: discard # axiom:best-effort(capture already failed; close is resource hygiene, the derivation errs regardless)
    return err("semantic_set_derivation: git capture failed (fail-closed): " & e.msg)
  let code = p.waitForExit()
  p.close()
  if code != 0:
    return err("semantic_set_derivation: git " & args & " failed (fail-closed, exit " &
      $code & "): " & outp)
  ok(outp)

proc probeTreeResolvable*(repoRoot: string; treeOid: string): Result[bool, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Probe proposition p1 — the tree OID resolves in the CALLER's object
  ## store. A malformed OID is an err (the caller treats any probe failure as
  ## "검증 불가" → never REUSED, p4).
  if not isHexLen(treeOid, 40):
    return err("semantic_set_derivation: probe tree OID is not 40-hex: '" &
      treeOid & "' (fail-closed)")
  let r = runGitOrErr(repoRoot, "rev-parse --verify --quiet " & treeOid & "^{tree}")
  if r.isErr:
    return err(r.error)
  ok(true)

proc listTreeUniverse*(repoRoot: string; treeOid: string): Result[seq[TreeElement], string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## TreeUniverse(R) — the full recursive ls-tree of the tested tree, from
  ## the git object store ONLY (the working directory is never read).
  if not isHexLen(treeOid, 40):
    return err("semantic_set_derivation: tested tree OID is not 40-hex (fail-closed)")
  let r = runGitOrErr(repoRoot, "ls-tree -r --full-tree -z " & treeOid)
  if r.isErr:
    return err(r.error)
  parseLsTreeZ(r.get)

type
  SemanticSetDerivation* = object
    ## The full derivation outcome — the S digest plus the partition counts
    ## the machine-asserted completeness rests on.
    semanticDigest*: string   ## ⑤ v3 — sha256 over the sorted S record stream
    universeCount*: int       ## |TreeUniverse(R)|
    semanticCount*: int       ## |S|
    excludedCount*: int       ## |N|
    probeTreeOid*: string     ## the probe anchor (out-of-key; provenance only)

proc verifyPartition*(elements: seq[TreeElement]): Result[tuple[semantic: seq[TreeElement],
    excluded: int], string] {.raises: [].} =
  ## 분할 검증 — S ∪ N == TreeUniverse with each path on exactly one side.
  ## Classification is a total function, so the machine assertion is: every
  ## element lands in exactly one class (by construction) and the counts sum
  ## to the universe; the parse layer already rejected duplicate paths, so
  ## overlap is impossible — this proc makes the completeness explicit and
  ## keeps the semantic members in tree order (sorted downstream).
  var semantic: seq[TreeElement] = @[]
  var excluded = 0
  for e in elements:
    # case-converted: classifyPath(e.path)
    if classifyPath(e.path) == "excluded": inc excluded
    else: semantic.add(e)
  if semantic.len + excluded != elements.len:
    return err("semantic_set_derivation: partition does not cover the universe " &
      "(S=" & $semantic.len & " N=" & $excluded & " universe=" & $elements.len &
      ") (fail-closed)")
  ok((semantic, excluded))

proc verifyInclusionWitness*(elements: seq[TreeElement];
    witnesses: openArray[string]): Result[bool, string] {.raises: [].} =
  ## 포함-증인 검증 — W ⊆ S ∧ W ∩ N = ∅. Every known input must (a) exist in
  ## the tested tree and (b) classify semantic (never excluded). ANY violation
  ## is a derivation FAIL (the caller falls back to execution — fail-closed),
  ## because an excluded known input would mean the key silently ignores a
  ## real input.
  for w in witnesses:
    var present = false
    var excluded = false
    for e in elements:
      if e.path == w:
        present = true
        excluded = classifyPath(w) == "excluded"
        break
    if not present:
      return err("semantic_set_derivation: known input missing from the tested tree (fail-closed): " & w)
    if excluded:
      return err("semantic_set_derivation: known input '" & w &
        "' is excluded by the no-effect table — W ∩ N ≠ ∅ (fail-closed)")
  ok(true)

proc deriveSemanticSet*(repoRoot: string; treeOid: string;
    witnesses: openArray[string]): Result[SemanticSetDerivation, string] {.
  raises: [CatchableError, OSError, Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The full derivation: table self-check → TreeUniverse(R) from git objects
  ## → partition verification → inclusion-witness verification → S digest.
  ## Every step fail-closed; the working directory is never read.
  let tableProblem = validateExclusionTable()
  if tableProblem.len > 0:
    return err(tableProblem)
  let universe =
    try: listTreeUniverse(repoRoot, treeOid)
    except CatchableError as e:
      return err("semantic_set_derivation: universe listing raised (fail-closed): " & e.msg)
  if universe.isErr:
    return err(universe.error)
  if universe.get.len == 0:
    return err("semantic_set_derivation: the tested tree has an empty universe (fail-closed)")
  let partition = verifyPartition(universe.get)
  if partition.isErr:
    return err(partition.error)
  let witness = verifyInclusionWitness(universe.get, witnesses)
  if witness.isErr:
    return err(witness.error)
  ok(SemanticSetDerivation(
    semanticDigest: semanticDigestFromRecords(partition.get.semantic),
    universeCount: universe.get.len,
    semanticCount: partition.get.semantic.len,
    excludedCount: partition.get.excluded,
    probeTreeOid: treeOid))

# ---------------------------------------------------------------------------
# Canonical contract constants
# ---------------------------------------------------------------------------

const
  JudgmentKeyScheme* = "axiom.judgment.cas.key.v5"
    ## Domain separator for the judgment key wire - keys of different eras can
    ## never collide across scheme revisions. v5 is the M-TREE cutover: (1)
    ## (the test-source closure) and (3) (the fixture set) are now derived from
    ## the TESTED tree's git objects instead of the working directory
    ## (verification/tested_tree_closure.nim) - the v4 (1) was a WORKDIR-relative
    ## ONE-HOP walk (core/gate/transitive_hash.nim) whose package-style
    ## imports never resolved, so the measured closure was 19 files with
    ## depth >= 2 = 0: the identity did not cover the sources the judged test
    ## actually compiles. v5 walks the closure multi-hop from the tested tree
    ## (workdir-independent - the plan and the attest derive the same closure
    ## from the same tree) and classifies every import under the R-NT rule
    ## (tree member / pinned external / build-generated / unresolved). v4 is
    ## the p2 compliance cutover:
    ## the v3 wire still carried `verifierIdentity` - the KEPT verifier-identity
    ## pattern hashed over B's base tree OID (evidence_cas.nim
    ## collectVerifierIdentityInputs) - so every main landing advanced B^{tree}
    ## and re-keyed every closure even when S was provably unchanged: the same
    ## over-invalidation v1.0.3 removed from component (5), resurrected through a
    ## narrowing-only member. v1.0.4 applies sec.4.1 p2 literally - a tree OID
    ## appears NOWHERE in the closure wire (the type is the contract) - by
    ## removing the member entirely; the verifier's execution identity stays
    ## bound by (4) toolchainBundle + (8) compilerPins (sec.5(e)) and the verifier's
    ## source/policy/spec inputs by (5) S. v3 binds (5) to the semantic set digest
    ## S = TreeUniverse(R) - N (one derivation authority:
    ## verification/semantic_set_derivation.nim) - a STRICT narrowing: every
    ## v3-advancing change also advanced v2, so a v3 REUSED implies the v2
    ## closure identical too. The cutover orphans every v4-era record in one
    ## coherent generation (the v2->v3 and v3->v4 precedent: they remain
    ## immutable ledger history and can never re-verify as - or collide with -
    ## a v5 append); the new generation's first run is EXECUTED and re-mints.
    ## The payload schema is UNCHANGED (the projection members did not move -
    ## only the closure->key derivation), so the ledger's payloadSha256 sealing
    ## inherits verbatim.
  JudgmentPayloadSchema* = "axiom.judgment.cas.v2"
    ## The judgment projection schema - carried inside the payload; a record
    ## whose payload carries any other value is corrupt (fail-closed). v2
    ## removes the run-scope `cle.evidenceId` member: the payload is now a
    ## PURE function of the closure - same closure => byte-identical payload,
    ## so a second EXECUTED run of the same closure produces exactly the
    ## stored bytes and the ledger's same-key/different-payload guard can
    ## never fire on a legitimate re-derivation.
  JudgmentVerdictAcceptAll* = "KERNEL_ACCEPT_ALL"
    ## The only reusable verdict - every recorded kernel ACCEPT fact is an
    ## ACCEPT of the canonical 17-fact set. A timeout FAIL (or any other
    ## outcome) is never a REUSED candidate.
  JudgmentEnabledEnv* = "AXIOM_JUDGMENT_CAS_ENABLED"
  JudgmentRecordPathEnv* = "AXIOM_JUDGMENT_CAS_RECORD_PATH"
  JudgmentDecisionPathEnv* = "AXIOM_JUDGMENT_CAS_DECISION_PATH"
    ## The plan stage's decision file ({basis, evidenceKey, reason}). The
    ## former `ax cert judgment-plan --decision <path>` writer is DELETED
    ## (historical/retired landing path); the file shape remains for the
    ## local plan/attest wrappers and their tests.
  JudgmentTestedTreeOidEnv* = "AXIOM_JUDGMENT_CAS_TESTED_TREE_OID"
    ## The TESTED tree's git tree OID - the b-probe-tree ANCHOR (contract
    ## component (5)'s probe, v3): the executor checkout's tree,
    ## `git rev-parse HEAD^{tree}` at the plan/attest step. It is derived
    ## from the caller's object store, NEVER enters the key (the key carries
    ## the semantic set digest derived from it), and is recorded in the
    ## plan's decision file as provenance (cross-checked at attest).
    ## This module performs no git itself - the derivation authority
    ## (verification/semantic_set_derivation.nim) shells the ls-tree.
  JudgmentForceExecutionEnv* = "AXIOM_JUDGMENT_CAS_FORCE_EXECUTED"
    ## The workflow's explicit force-execution trigger: set to "1" by the
    ## admission workflow when its LANDING predicate fires - the merge_group
    ## venue must SHOW a fresh execution, so the plan's reuse path is blocked
    ## (jExecuted regardless of ledger state). Unset/other = current behavior.
  JudgmentMergeGroupEvent* = "merge_group"
    ## The GitHub event name of the landing venue. Belt trigger: inside the
    ## admission callee `GITHUB_EVENT_NAME` inherits the CALLER's event
    ## (observed live: `venue=landing` on the merge_group callee run
    ## 38983713057, `venue=preflight` on the pull_request callee runs
    ## 38990620435/38983249224), so the belt is LIVE code there - it arms the
    ## gate exactly when the caller venue is the merge_group landing, even
    ## if the explicit env wiring has not landed yet. Outside a GitHub
    ## runner the variable is unset and the belt is inert (local/dev runs
    ## keep the current behavior).
  S1aTestSourcePath* = "tests/unit/test_s1a_lean_golden.nim"
    ## The judged test source - closure component (1)'s root.
  GoldenFixturePaths*: array[3, string] = [
    "tests/golden/sub_postcondition.nim",
    "tests/golden/identity_postcondition.nim",
    "tests/golden/mul_div_body.nim"]
    ## The three golden fixture files - closure component (3), fixed sorted
    ## order (sub, identity, mulDiv).
  JudgmentRecipePaths*: array[5, string] = [
    "Makefile",
    "config.nims",
    "tests/config.nims",
    "config/effects.nims",
    "nimble.lock"]
    ## The build-recipe/compile-flag set - closure component (7) (the contract
    ## names the Makefile recipe + tests/config.nims integrity guard), fixed
    ## order.
  CanonicalKernelAcceptCount* = 17
    ## The measured kernel-ACCEPT fact count of the s1a golden test (3 direct
    ## canonicalLeanKernelCheck calls + 14 inside executeCanonicalVerification).
    ## Part of the judgment contract: a run with any other count is not the
    ## canonical judgment and produces no record.
  CanonicalProbeCount* = 14
    ## The measured canonical-chain probe count (executeCanonicalVerification
    ## invocations: 1 sub + 1 mulDiv + 1 identity + 2 sub-determinism +
    ## 4 toolchain-fingerprint + 1 old-constant + 1 canonical-evidence +
    ## 1 evidenceId + 2 KAA-projection + 2 splice = 14).
  CanonicalTheoremIdentities*: array[4, string] = [
    "identityPostcondition_post",
    "mulDivRoundtrip_post",
    "normalizeMaxWorkers_post",
    "subPostcondition_post"]
    ## The theorem identities of the 17 ACCEPT facts - fixed sorted order.
    ## These are the DECLARED Lean theorem names of the rendered artifacts
    ## (canonical_verification.nim: `theorem <name>_post`), i.e. exactly the
    ## receiptTheoremIdentity each issued receipt carries.
  CanonicalAcceptsByTheorem*: array[4, int] = [3, 2, 1, 11]
    ## ACCEPT facts per theorem identity, aligned with
    ## CanonicalTheoremIdentities (sorted): identityPostcondition_post x3
    ## (2 chain + 1 direct), mulDivRoundtrip_post x2 (1 chain + 1 direct),
    ## normalizeMaxWorkers_post x1 (direct), subPostcondition_post x11
    ## (all chain). The sum is CanonicalKernelAcceptCount.

# ---------------------------------------------------------------------------
# Judgment subjects - the 4 GO-critical admission tests (contract sec.1)
# ---------------------------------------------------------------------------
#
# The s1a golden test was the Phase-3 slice; the other three GO-critical
# admission tests reuse the SAME 9-component closure machine, the SAME
# 5-condition reuse basis, and the SAME record envelope. Only the per-test
# judgment evidence set (the payload body - contract sec.5 (d)) and the
# per-test closure roots differ:
#   proof_integrity - pure predicate judgment, kernel 0 runs: the verdict is
#     the canonical checkpoint verdict set of isVkdAdmissible/isDeepVerified.
#   d2_golden - kernel 14 runs: the receipt identity 4 + the 5-fold C1
#     identity chain of the judged d2Golden canonical execution.
#   d2_persist - the persistence loop judgment: kernel 1 run + the
#     cert_writer->reader round-trip checkpoint set.
# The s1a key wire is NOT touched: its closure members, payload schema and
# verdict stay byte-identical, so every s1a record ever minted (and the live
# b5b10096965b cycle) remains reachable. Cross-subject key separation is
# structural: component (1) is the SUBJECT'S OWN test source transitive hash.

const
  ProofIntegrityTestSourcePath* = "tests/unit/proof_integrity_test.nim"
  D2GoldenTestSourcePath* = "tests/unit/test_d2_golden.nim"
  D2PersistTestSourcePath* = "tests/unit/test_d2_persist.nim"

  ProofIntegrityFixturePaths*: array[1, string] = [
    "src/core/vault/vault_manager_spec.nim"]
    ## The one file the proof-integrity suite reads at runtime (readSource -
    ## the source-fingerprint stage-2 inputs). Closure component (3).
  D2GoldenFixturePaths*: array[0, string] = []
    ## The d2_golden judged artifact is the inline D2GoldenSource constant -
    ## no file fixtures (component (3) = chained digest over the empty set).
  D2PersistFixturePaths*: array[0, string] = []
    ## d2_persist writes/reads a temp cert dir it creates - no repo fixtures.

  ProofIntegrityPayloadSchema* = "axiom.judgment.cas.proof_integrity.v1"
  D2GoldenPayloadSchema* = "axiom.judgment.cas.d2_golden.v1"
  D2PersistPayloadSchema* = "axiom.judgment.cas.d2_persist.v1"

  JudgmentVerdictPredicatePassAll* = "PREDICATE_PASS_ALL"
    ## The only reusable verdict of the proof-integrity subject: every
    ## canonical checkpoint observed its canonical predicate verdict.
  JudgmentVerdictPersistLoopVerified* = "PERSIST_LOOP_VERIFIED"
    ## The only reusable verdict of the d2_persist subject: the kernel-backed
    ## certificate survived the real writer->reader round-trip.

  ProofIntegrityCheckpointCount* = 12
    ## The canonical predicate checkpoints of the proof-integrity judgment.
  D2GoldenKernelRunCount* = 14
    ## The measured kernel-execution count of the d2_golden suite (Stage 1 x4,
    ## Stage 2 x2, Stage 3 x2, Stage 4 chain x5, golden summary x1).
  D2PersistKernelRunCount* = 1
    ## The measured kernel-execution count of the d2_persist suite (Stage 1).
  D2GoldenTheoremIdentity* = "d2Golden"
    ## The theorem identity of both d2 subjects' judged canonical execution.

  CanonicalProofIntegrityCheckpoints*: array[12, string] = [
    "admissionAdmit",
    "admissionExemptIsScopeInconsistency",
    "admissionNoObligationRejects",
    "emptyScopeDegradedMode",
    "freshCertAccepts",
    "kernelScopeSymbolInDenominator",
    "kernelScopeSymbolOutOfDenominator",
    "kernelSymbolInDenominator",
    "kernelSymbolNotInDenominator",
    "nonKernelMemberNotChecked",
    "renewedCertAccepts",
    "staleCertSourceHashMismatch"]
    ## The canonical checkpoint names - fixed sorted order.
  CanonicalProofIntegrityVerdicts*: array[12, string] = [
    "varAdmit",
    "varScopeInconsistency",
    "varReject",
    "dvcSuccess",
    "dvcSuccess",
    "true",
    "false",
    "dvcSuccess",
    "dvcNotInKernelScope",
    "dvcSuccess",
    "dvcSuccess",
    "dvcNotCurrent"]
    ## The canonical verdict per checkpoint, aligned with
    ## CanonicalProofIntegrityCheckpoints: admissionAdmit->varAdmit,
    ## admissionExemptIsScopeInconsistency->varScopeInconsistency,
    ## admissionNoObligationRejects->varReject, emptyScopeDegradedMode->
    ## dvcSuccess, freshCertAccepts->dvcSuccess,
    ## kernelScopeSymbolInDenominator->true,
    ## kernelScopeSymbolOutOfDenominator->false,
    ## kernelSymbolInDenominator->dvcSuccess,
    ## kernelSymbolNotInDenominator->dvcNotInKernelScope,
    ## nonKernelMemberNotChecked->dvcSuccess, renewedCertAccepts->dvcSuccess,
    ## staleCertSourceHashMismatch->dvcNotCurrent.

  CanonicalD2PersistLoopCheckpoints*: array[7, string] = [
    "evidenceLeanVerified",
    "kernelFlagFromKaa",
    "leanCompilerVerified",
    "statusCertLeanVerified",
    "statusConsistentWithEvidence",
    "tierLeanVerified",
    "writerPersisted"]
    ## The canonical writer->reader loop checkpoints - fixed sorted order.

type
  JudgmentSubject* = enum
    jsS1aGolden
    jsProofIntegrity
    jsD2Golden
    jsD2Persist

func subjectName*(s: JudgmentSubject): string {.raises: [].} =
  # case-converted: s
  result = if s == jsS1aGolden: "s1a"
  elif s == jsProofIntegrity: "proof_integrity"
  elif s == jsD2Golden: "d2_golden"
  else: "d2_persist"

func parseJudgmentSubject*(name: string): Result[JudgmentSubject, string] {.
    raises: [], axiomDecision.} =
  for s in JudgmentSubject:
    if subjectName(s) == name:
      return ok(s)
  err("judgment_cas: unknown judgment subject '" & name &
    "' (known: s1a, proof_integrity, d2_golden, d2_persist)")

func allJudgmentSubjects*: array[4, JudgmentSubject] {.raises: [].} =
  [jsS1aGolden, jsProofIntegrity, jsD2Golden, jsD2Persist]

func allJudgmentSubjectsJson*: string {.raises: [].} =
  ## The canonical read-only projection of the judgment subject SSOT -
  ## `{"subjects":[...]}` in SSOT (enum) order, RFC 8785 canonical bytes.
  ## `ax cert judgment-subjects --json` echoes it verbatim; pure, no side
  ## effects, no network.
  var names = newJArray()
  for s in allJudgmentSubjects():
    names.add(%subjectName(s))
  canonicalJsonString(%*{"subjects": names})

func subjectTestSourcePath*(s: JudgmentSubject): string {.raises: [].} =
  # case-converted: s
  result = if s == jsS1aGolden: S1aTestSourcePath
  elif s == jsProofIntegrity: ProofIntegrityTestSourcePath
  elif s == jsD2Golden: D2GoldenTestSourcePath
  else: "d2_persist"

func subjectPayloadSchema*(s: JudgmentSubject): string {.raises: [].} =
  # case-converted: s
  result = if s == jsS1aGolden: JudgmentPayloadSchema
  elif s == jsProofIntegrity: ProofIntegrityPayloadSchema
  elif s == jsD2Golden: D2GoldenPayloadSchema
  else: "d2_persist"

func subjectDecisionPathEnv*(s: JudgmentSubject): string {.raises: [].} =
  ## The plan stage's decision-file env - s1a keeps its unsuffixed name (the
  ## landed wire); the extension subjects are suffixed per subject.
  # case-converted: s
  result = if s == jsS1aGolden: JudgmentDecisionPathEnv
  elif s == jsProofIntegrity: "AXIOM_JUDGMENT_CAS_DECISION_PATH_PROOF_INTEGRITY"
  elif s == jsD2Golden: "AXIOM_JUDGMENT_CAS_DECISION_PATH_D2_GOLDEN"
  else: "d2_persist"

func subjectRecordPathEnv*(s: JudgmentSubject): string {.raises: [].} =
  # case-converted: s
  result = if s == jsS1aGolden: JudgmentRecordPathEnv
  elif s == jsProofIntegrity: "AXIOM_JUDGMENT_CAS_RECORD_PATH_PROOF_INTEGRITY"
  elif s == jsD2Golden: "AXIOM_JUDGMENT_CAS_RECORD_PATH_D2_GOLDEN"
  else: "d2_persist"

func subjectEvidencePathEnv*(s: JudgmentSubject): string {.raises: [].} =
  ## The armed flush target env the SUBJECT'S test binary reads.
  # case-converted: s
  result = if s == jsS1aGolden: "AXIOM_JUDGMENT_CAS_EVIDENCE_PATH"
  elif s == jsProofIntegrity: "AXIOM_JUDGMENT_CAS_EVIDENCE_PATH_PROOF_INTEGRITY"
  elif s == jsD2Golden: "AXIOM_JUDGMENT_CAS_EVIDENCE_PATH_D2_GOLDEN"
  else: "d2_persist"

# ---------------------------------------------------------------------------
# Judgment closure - the 9 components + the verifier identity (pure)
# ---------------------------------------------------------------------------

type
  JudgmentClosure* = object
    ## The declared member set of the judgment key. This object is the whole
    ## derivation surface: a caller cannot feed an input that is not one of
    ## the nine contract components (docs/spec/test_judgment_cas_contract.md
    ## sec.4) or a narrowing-only member without widening this type, and the
    ## type is the contract.
    testSourceClosure*: string       ## (1)+(2) transitive hash of the s1a test source
    goldenFixtures*: string          ## (3) chained digest over the 3 fixture files
    toolchainBundle*: string         ## (4) measured bundle digest (computeBundleDigest)
    semanticSetDigest*: string       ## (5) v3 - S = TreeUniverse(R) - N set digest (semantic_set_derivation)
    envSnapshot*: string             ## (6) raw env snapshot digest (receipt-style)
    recipe*: string                  ## (7) chained digest over JudgmentRecipePaths
    compilerPins*: string            ## (8) NimVersion | SemanticProfileV1Hash | Z3 pin
    executionConfig*: string         ## (9) execution-config digest (canonical run contract)
    completenessKeys*: array[4, string] ## narrowing-only: re-derived CompletenessEvidence keys
    schemaVersion*: string           ## narrowing-only: VERIFICATION_SCHEMA_VERSION
    pinIdentity*: string             ## narrowing-only: the pinned external dependency
                                    ## identities the closure rests on (R-NT (b) -
                                    ## the nimble.lock entries). It RECORDS which
                                    ## pin the reuse rests on; it adds NO new
                                    ## invalidation: any pin change already advances
                                    ## (5) (nimble.lock is a normative exact path -
                                    ## W intersect N = empty enforced) and (7) (the recipe
                                    ## member), so the key advances on a pin change
                                    ## with or without this member. Narrowing-only:
                                    ## it can only turn a REUSED into an EXECUTED.

const
  JudgmentClosureComponentNames*: array[9, string] = [
    "testSourceClosure",
    "goldenFixtures",
    "toolchainBundle",
    "semanticSetDigest",
    "envSnapshot",
    "recipe",
    "compilerPins",
    "executionConfig",
    "completenessKeys"]
    ## The key-participating members in closureWire order - the diagnostic
    ## names. A diagnostic digest is a pure projection of the SAME canonical
    ## value the key binds, never a second identity input.

type
  JudgmentClosureDiagnostics* = object
    ## Out-of-key diagnostics of ONE collected closure - the per-component
    ## projection that lets the attest NAME the component which diverged when
    ## the full keys already mismatch. It is derived from the values the
    ## closure was built with (never re-measured) and it NEVER enters
    ## closureWire: it explains a key mismatch, it cannot relax one.
    componentDigests*: array[9, string]
      ## sha256 of each component's one-key canonical wire object (the
      ## completenessKeys member uses the array serialization) - the exact
      ## canonical value the key binds, hashed on its own.
    envPartDigests*: array[6, string]
      ## sha256 of each raw env snapshot part (PATH/TMPDIR/LEAN/IRCHECK/
      ## STATE_DIR/cwd). The raw values stay out of the decision file; only
      ## their digests are recorded.

  JudgmentClosureComponent* = object
    ## One named component diagnostic carried on the plan into the decision
    ## file ({name, digest}). OUT-OF-KEY: it never enters closureWire - it
    ## only lets a later key mismatch name the diverging input.
    name*: string
    digest*: string

func closureComponentDigest(c: JudgmentClosure; name: string): string {.raises: [].} =
  ## The one-key canonical serialization of ONE closure member - the same
  ## canonicalJsonString grammar closureWire uses for that member, so the
  ## digest names exactly the bytes the key commits to.
  if name == "testSourceClosure":
    sha256Hex(canonicalJsonString(%*{"testSourceClosure": c.testSourceClosure}))
  elif name == "goldenFixtures":
    sha256Hex(canonicalJsonString(%*{"goldenFixtures": c.goldenFixtures}))
  elif name == "toolchainBundle":
    sha256Hex(canonicalJsonString(%*{"toolchainBundle": c.toolchainBundle}))
  elif name == "semanticSetDigest":
    sha256Hex(canonicalJsonString(%*{"semanticSetDigest": c.semanticSetDigest}))
  elif name == "envSnapshot":
    sha256Hex(canonicalJsonString(%*{"envSnapshot": c.envSnapshot}))
  elif name == "recipe":
    sha256Hex(canonicalJsonString(%*{"recipe": c.recipe}))
  elif name == "compilerPins":
    sha256Hex(canonicalJsonString(%*{"compilerPins": c.compilerPins}))
  elif name == "executionConfig":
    sha256Hex(canonicalJsonString(%*{"executionConfig": c.executionConfig}))
  elif name == "completenessKeys":
    sha256Hex(canonicalJsonString(%*{"completenessKeys": c.completenessKeys}))
  else:
    ""

func closureDiagnosticsOf*(c: JudgmentClosure): JudgmentClosureDiagnostics {.raises: [].} =
  ## Project the already-built closure into its per-component diagnostics.
  ## Pure - the values are the ones the closure was constructed with, so the
  ## diagnostics cannot drift from the key inputs.
  var d = JudgmentClosureDiagnostics()
  for i, name in JudgmentClosureComponentNames:
    d.componentDigests[i] = closureComponentDigest(c, name)
  d

func closureComponentsOf*(d: JudgmentClosureDiagnostics): seq[JudgmentClosureComponent] {.
    raises: [].} =
  ## The plan's wire form of the diagnostics: one {name, digest} per component,
  ## in closureWire order. Out-of-key - carried to the decision file only.
  result = @[]
  for i, name in JudgmentClosureComponentNames:
    result.add(JudgmentClosureComponent(name: name, digest: d.componentDigests[i]))

func closureWire*(c: JudgmentClosure): string {.raises: [].} =
  ## Canonical closure serialization - fixed member set, RFC 8785 key order,
  ## explicit separators, UTF-8 bytes.
  canonicalJsonString(%*{
    "schema": JudgmentKeyScheme,
    "testSourceClosure": c.testSourceClosure,
    "goldenFixtures": c.goldenFixtures,
    "toolchainBundle": c.toolchainBundle,
    "semanticSetDigest": c.semanticSetDigest,
    "envSnapshot": c.envSnapshot,
    "recipe": c.recipe,
    "compilerPins": c.compilerPins,
    "executionConfig": c.executionConfig,
    "completenessKeys": c.completenessKeys,
    "schemaVersion": c.schemaVersion,
    "pinIdentity": c.pinIdentity})

func deriveJudgmentKey*(c: JudgmentClosure): string {.raises: [].} =
  ## JudgmentKey = H(canonical closure wire). Pure.
  sha256Hex(closureWire(c))

func validateJudgmentClosure*(c: JudgmentClosure): string {.raises: [].} =
  ## "" = well-formed; otherwise the rejection reason. Every digest member is
  ## 64-hex, the tested tree OID is a 40-hex git OID; empty is never valid - a
  ## missing input surfaces here instead of degenerating the identity.
  for (label, value) in [("testSourceClosure", c.testSourceClosure),
                         ("goldenFixtures", c.goldenFixtures),
                         ("toolchainBundle", c.toolchainBundle),
                         ("semanticSetDigest", c.semanticSetDigest),
                         ("envSnapshot", c.envSnapshot),
                         ("recipe", c.recipe),
                         ("compilerPins", c.compilerPins),
                         ("executionConfig", c.executionConfig)]:
    if not isHexOfLen(value, 64):
      return "judgment_cas: closure " & label & " must be 64 lowercase hex chars (fail-closed)"
  for i, k in c.completenessKeys:
    if not isHexOfLen(k, 64):
      return "judgment_cas: closure completenessKeys[" & $i & "] must be 64 lowercase hex chars (fail-closed)"
  if c.schemaVersion != $VERIFICATION_SCHEMA_VERSION:
    return "judgment_cas: closure schemaVersion must be the current VERIFICATION_SCHEMA_VERSION (fail-closed)"
  # The pin identity is a canonical record - the lock entries joined by "|",
  # each "name@version#vcsRevision#sha1". A whitespace or control character
  # in it means the record was not built by the derivation (fail-closed).
  for ch in c.pinIdentity:
    if ch in {' ', '\t', '\n', '\r'}:
      return "judgment_cas: closure pinIdentity carries a whitespace character (fail-closed)"
  ""

func envSnapshotParts*(path, tmpdir, leanCmd, ircheckCmd, stateDir,
                       cwd: string): array[6, string] {.raises: [].} =
  ## Closure component (6)'s six RAW parts, in wire order. The original text of
  ## each variable, no canonicalization; an unset variable contributes its
  ## empty string. Exposed so the bundled diagnostics can digest the SAME
  ## values the snapshot was built from (never a second env read).
  ["PATH=" & path,
   "TMPDIR=" & tmpdir,
   "AXIOM_LEAN_CMD=" & leanCmd,
   "AXIOM_IRCHECK_CMD=" & ircheckCmd,
   "AXIOM_STATE_DIR=" & stateDir,
   "cwd=" & cwd]

func envSnapshotDigestFromParts*(parts: array[6, string]): string {.raises: [].} =
  ## The one (6) formula: the parts joined by "\n" plus the trailing newline.
  sha256Hex(parts.join("\n") & "\n")

func envSnapshotDigest*(path: string; tmpdir, leanCmd, ircheckCmd, stateDir: string;
                        cwd: string): string {.raises: [].} =
  ## Closure component (6) - the RAW env snapshot the kernel receipts digest
  ## ("receipt over raw text"): the original text of each variable, one per
  ## line, no canonicalization. An unset variable contributes its empty
  ## string - the snapshot is over the OBSERVED environment, and any change
  ## (even whitespace) moves the key. Byte-identical to the pre-refactor
  ## concatenation (pinned by tests/unit/test_judgment_cas.nim).
  envSnapshotDigestFromParts(envSnapshotParts(path, tmpdir, leanCmd, ircheckCmd,
    stateDir, cwd))

# ---------------------------------------------------------------------------
# Judgment evidence - the measured minimal set (the test's emission)
# ---------------------------------------------------------------------------

type
  JudgmentAcceptFacts* = object
    ## The kernel-ACCEPT facts observed in one test process (the
    ## lean_kernel_boundary observation log, aggregated).
    acceptsByTheorem*: array[4, int]  ## aligned with CanonicalTheoremIdentities
    unknownTheorems*: seq[string]     ## ACCEPT facts outside the canonical set

func aggregateAcceptFacts*(accepts: openArray[tuple[theoremIdentity: string, inputIdentity: string]]): JudgmentAcceptFacts {.
    raises: [].} =
  ## Aggregate the observed ACCEPT log into the per-theorem counts. An ACCEPT
  ## outside the canonical theorem set is recorded as an anomaly - it can
  ## never pass validation, and it is never silently dropped.
  var facts = JudgmentAcceptFacts(unknownTheorems: @[])
  for (thm, _) in accepts:
    var idx = -1
    for i, canonical in CanonicalTheoremIdentities:
      if thm == canonical:
        idx = i
        break
    if idx >= 0:
      inc facts.acceptsByTheorem[idx]
    else:
      facts.unknownTheorems.add(thm)
  facts

type
  JudgmentFoldIdentity* = object
    ## The 6-fold identity of the judged canonical execution (sub fixture).
    inputHash*: string
    irHash*: string
    obligationHash*: string
    leanSourceHash*: string
    kaaIdentity*: string
    artifactIdentity*: string

  JudgmentCleIdentity* = object
    ## The CLE identity members of the judged canonical execution - the
    ## CLOSURE-PURE projection only. The CLE's `evidenceId` is deliberately
    ## absent: it is H(boundId|...) and the sec.2.1a bound identity transitively
    ## binds the checkout's HEAD commit (subjectGitRef), a run-scope digest -
    ## carrying it made the payload bytes commit-dependent for the same
    ## closure (the R2 same-key/different-payload defect). The type is the
    ## separation surface: a caller cannot feed a run-scope member into the
    ## payload.
    cleKaaDigest*: string
    cleCanonicalKaaJson*: string
    cleToolchainFingerprint*: string

  JudgmentMeasuredEvidence* = object
    kernelAcceptCount*: int
    probeCount*: int
    facts*: JudgmentAcceptFacts
    fold*: JudgmentFoldIdentity
    cle*: JudgmentCleIdentity

func judgmentEvidenceWire*(e: JudgmentMeasuredEvidence; completenessKeys: array[4, string];
                           executionEpoch: string): string {.raises: [].} =
  ## The canonical judgment projection - the payload bytes and the witness
  ## projection source. The verdict field is REQUIRED (historical P7b-shape
  ## binding - the retired mint path): the projection states the verdict it
  ## claims. Pure function of its
  ## inputs: every member is closure-scoped (fold + the CLE closure-pure
  ## members + counts + verdict + epoch), so the same closure re-measured by
  ## a later run yields byte-identical payload. Provenance excluded.
  canonicalJsonString(%*{
    "schemaVersion": JudgmentPayloadSchema,
    "verdict": JudgmentVerdictAcceptAll,
    "kernelAcceptCount": e.kernelAcceptCount,
    "probeCount": e.probeCount,
    "acceptsByTheorem": {
      CanonicalTheoremIdentities[0]: e.facts.acceptsByTheorem[0],
      CanonicalTheoremIdentities[1]: e.facts.acceptsByTheorem[1],
      CanonicalTheoremIdentities[2]: e.facts.acceptsByTheorem[2],
      CanonicalTheoremIdentities[3]: e.facts.acceptsByTheorem[3]},
    "fold": {
      "inputHash": e.fold.inputHash,
      "irHash": e.fold.irHash,
      "obligationHash": e.fold.obligationHash,
      "leanSourceHash": e.fold.leanSourceHash,
      "kaaIdentity": e.fold.kaaIdentity,
      "artifactIdentity": e.fold.artifactIdentity},
    "cle": {
      "cleKaaDigest": e.cle.cleKaaDigest,
      "cleCanonicalKaaJson": e.cle.cleCanonicalKaaJson,
      "cleToolchainFingerprint": e.cle.cleToolchainFingerprint},
    "completenessKeys": completenessKeys,
    "executionEpoch": executionEpoch})

func exactFieldSet(node: JsonNode; allowed: openArray[string]; what: string): string {.
    raises: [].} =
  ## "" when the object carries EXACTLY the allowed field set - a missing or
  ## EXTRA field is a contract violation. Extra fields matter for integrity,
  ## not hygiene: the payload bytes are the canonical serialization of the
  ## node, so an extra (potentially run-scope) field would flow into the
  ## stored bytes and break the same-closure => same-payload-bytes invariant
  ## (fail-closed).
  if node.len != allowed.len:
    return "judgment_cas: payload " & what & " must carry exactly " & $allowed.len &
      " canonical fields, got " & $node.len & " (fail-closed)"
  for key, _ in node.pairs:
    var known = false
    for a in allowed:
      if key == a:
        known = true
        break
    if not known:
      return "judgment_cas: payload " & what & " carries a non-canonical field '" &
        key & "' (fail-closed)"
  ""

func validateS1aJudgmentPayloadNode*(node: JsonNode): Result[JudgmentMeasuredEvidence, string] {.
    raises: [], axiomDecision.} =
  ## Strict validation of a judgment projection (from the test's evidence file
  ## or a stored record). Fail-closed on every contract:
  ##   * schemaVersion == JudgmentPayloadSchema
  ##   * verdict == JudgmentVerdictAcceptAll (only ALL-ACCEPT is reusable)
  ##   * kernelAcceptCount == 17 and probeCount == 14 (the canonical set)
  ##   * acceptsByTheorem == the canonical distribution (sum == 17)
  ##   * the 6-fold identity: six 64-hex fields
  ##   * the CLE identity: cleKaaDigest/cleToolchainFingerprint as 64-hex +
  ##     the canonical KAA JSON TEXT (non-empty string - its digest rides
  ##     separately as cleKaaDigest). The CLE's evidenceId is NOT a member:
  ##     it transitively binds the checkout commit (sec.2.1a subjectGitRef), a
  ##     run-scope digest the payload identity must never carry.
  ##   * completenessKeys == the re-derived golden keys (component (8) cross-check)
  ##   * executionEpoch: 64-hex
  ##   * EXACT field sets (top level, fold, cle): an extra field would change
  ##     the canonical bytes, so anything outside the canonical shape is
  ##     rejected - the payload can never grow a run-scope member back.
  if node.isNil or node.kind != JObject:
    return err("judgment_cas: judgment payload must be a JSON object (fail-closed)")
  let topError = exactFieldSet(node,
    ["schemaVersion", "verdict", "kernelAcceptCount", "probeCount",
     "acceptsByTheorem", "fold", "cle", "completenessKeys", "executionEpoch"],
    "top level")
  if topError.len > 0:
    return err(topError)
  template needStr(key: string): string =
    block:
      let v = node{key}
      if v.isNil or v.kind != JString or v.getStr().len == 0:
        return err("judgment_cas: payload field '" & key & "' missing/empty (fail-closed)")
      v.getStr()
  if needStr("schemaVersion") != JudgmentPayloadSchema:
    return err("judgment_cas: payload schemaVersion is not '" & JudgmentPayloadSchema & "' (fail-closed)")
  let verdict = needStr("verdict")
  if verdict != JudgmentVerdictAcceptAll:
    return err("judgment_cas: payload verdict '" & verdict & "' is not a reusable outcome \u{2014} only " &
      JudgmentVerdictAcceptAll & " is stored or reused (timeout FAIL included, fail-closed)")
  let acceptCount = node{"kernelAcceptCount"}
  if acceptCount.isNil or acceptCount.kind != JInt or acceptCount.getInt() != CanonicalKernelAcceptCount:
    return err("judgment_cas: payload kernelAcceptCount must be " & $CanonicalKernelAcceptCount &
      " (the canonical judgment set, fail-closed)")
  let probeCount = node{"probeCount"}
  if probeCount.isNil or probeCount.kind != JInt or probeCount.getInt() != CanonicalProbeCount:
    return err("judgment_cas: payload probeCount must be " & $CanonicalProbeCount &
      " (the canonical judgment set, fail-closed)")
  let byTheorem = node{"acceptsByTheorem"}
  if byTheorem.isNil or byTheorem.kind != JObject:
    return err("judgment_cas: payload acceptsByTheorem missing/malformed (fail-closed)")
  var facts = JudgmentAcceptFacts(unknownTheorems: @[])
  var total = 0
  for i, thm in CanonicalTheoremIdentities:
    let v = byTheorem{thm}
    if v.isNil or v.kind != JInt:
      return err("judgment_cas: payload acceptsByTheorem." & thm & " missing/not an int (fail-closed)")
    facts.acceptsByTheorem[i] = v.getInt()
    total += v.getInt()
  if total != CanonicalKernelAcceptCount:
    return err("judgment_cas: payload acceptsByTheorem sum " & $total & " != " &
      $CanonicalKernelAcceptCount & " (fail-closed)")
  for thm, v in byTheorem.pairs:
    var canonical = false
    for c in CanonicalTheoremIdentities:
      if thm == c: canonical = true; break
    if not canonical:
      return err("judgment_cas: payload acceptsByTheorem carries non-canonical theorem '" &
        thm & "' (fail-closed)")
  let fold = node{"fold"}
  if fold.isNil or fold.kind != JObject:
    return err("judgment_cas: payload fold missing (fail-closed)")
  let foldError = exactFieldSet(fold,
    ["inputHash", "irHash", "obligationHash", "leanSourceHash", "kaaIdentity",
     "artifactIdentity"], "fold")
  if foldError.len > 0:
    return err(foldError)
  template needHex(container: JsonNode; key: string): string =
    block:
      let v = container{key}
      if v.isNil or v.kind != JString or not isHexOfLen(v.getStr(), 64):
        return err("judgment_cas: payload field '" & key & "' must be 64 lowercase hex chars (fail-closed)")
      v.getStr()
  template needStrIn(container: JsonNode; key: string): string =
    block:
      let v = container{key}
      if v.isNil or v.kind != JString or v.getStr().len == 0:
        return err("judgment_cas: payload field '" & key & "' must be a non-empty string (fail-closed)")
      v.getStr()
  let cleError = exactFieldSet(node{"cle"},
    ["cleKaaDigest", "cleCanonicalKaaJson", "cleToolchainFingerprint"], "cle")
  if cleError.len > 0:
    return err(cleError)
  let measured = JudgmentMeasuredEvidence(
    kernelAcceptCount: CanonicalKernelAcceptCount,
    probeCount: CanonicalProbeCount,
    facts: facts,
    fold: JudgmentFoldIdentity(
      inputHash: needHex(fold, "inputHash"),
      irHash: needHex(fold, "irHash"),
      obligationHash: needHex(fold, "obligationHash"),
      leanSourceHash: needHex(fold, "leanSourceHash"),
      kaaIdentity: needHex(fold, "kaaIdentity"),
      artifactIdentity: needHex(fold, "artifactIdentity")),
    cle: JudgmentCleIdentity(
      cleKaaDigest: needHex(node{"cle"}, "cleKaaDigest"),
      cleCanonicalKaaJson: needStrIn(node{"cle"}, "cleCanonicalKaaJson"),
      cleToolchainFingerprint: needHex(node{"cle"}, "cleToolchainFingerprint")))
  let keysNode = node{"completenessKeys"}
  if keysNode.isNil or keysNode.kind != JArray or keysNode.len != 4:
    return err("judgment_cas: payload completenessKeys must be the 4-key array (fail-closed)")
  var keys: array[4, string]
  for i in 0 ..< 4:
    let v = keysNode[i]
    if v.isNil or v.kind != JString or not isHexOfLen(v.getStr(), 64):
      return err("judgment_cas: payload completenessKeys[" & $i & "] must be 64 lowercase hex chars (fail-closed)")
    keys[i] = v.getStr()
  if keys != goldenCompletenessKeys():
    return err("judgment_cas: payload completenessKeys diverge from the re-derived golden keys (component \u{2467} cross-check, fail-closed)")
  discard needHex(node, "executionEpoch")
  ok(measured)

func validateProofIntegrityPayloadNode*(node: JsonNode): Result[int, string] {.
    raises: [], axiomDecision.} =
  ## Strict validation of a proof-integrity judgment projection - the PURE
  ## PREDICATE set (kernel 0 runs). Fail-closed on every contract:
  ##   * schemaVersion == ProofIntegrityPayloadSchema
  ##   * verdict == JudgmentVerdictPredicatePassAll
  ##   * kernelRunCount == 0 (the subject runs no kernel)
  ##   * checkpointCount == ProofIntegrityCheckpointCount
  ##   * checkpointVerdicts == the canonical name->verdict map, exact set,
  ##     exact values (a deviating predicate observation is a FAILED test -
  ##     it can never be a reusable judgment)
  ##   * executionEpoch: 64-hex
  ##   * EXACT top-level field set (an extra field would change the canonical
  ##     bytes - fail-closed)
  if node.isNil or node.kind != JObject:
    return err("judgment_cas: judgment payload must be a JSON object (fail-closed)")
  let topError = exactFieldSet(node,
    ["schemaVersion", "verdict", "kernelRunCount", "checkpointCount",
     "checkpointVerdicts", "executionEpoch"], "top level")
  if topError.len > 0:
    return err(topError)
  template needStr(key: string): string =
    block:
      let v = node{key}
      if v.isNil or v.kind != JString or v.getStr().len == 0:
        return err("judgment_cas: payload field '" & key & "' missing/empty (fail-closed)")
      v.getStr()
  if needStr("schemaVersion") != ProofIntegrityPayloadSchema:
    return err("judgment_cas: payload schemaVersion is not '" &
      ProofIntegrityPayloadSchema & "' (fail-closed)")
  let verdict = needStr("verdict")
  if verdict != JudgmentVerdictPredicatePassAll:
    return err("judgment_cas: payload verdict '" & verdict & "' is not a reusable outcome \u{2014} only " &
      JudgmentVerdictPredicatePassAll & " is stored or reused (fail-closed)")
  let runs = node{"kernelRunCount"}
  if runs.isNil or runs.kind != JInt or runs.getInt() != 0:
    return err("judgment_cas: payload kernelRunCount must be 0 (the pure predicate judgment, fail-closed)")
  let count = node{"checkpointCount"}
  if count.isNil or count.kind != JInt or count.getInt() != ProofIntegrityCheckpointCount:
    return err("judgment_cas: payload checkpointCount must be " & $ProofIntegrityCheckpointCount &
      " (the canonical predicate set, fail-closed)")
  let verdicts = node{"checkpointVerdicts"}
  if verdicts.isNil or verdicts.kind != JObject:
    return err("judgment_cas: payload checkpointVerdicts missing/malformed (fail-closed)")
  for i, name in CanonicalProofIntegrityCheckpoints:
    let v = verdicts{name}
    if v.isNil or v.kind != JString:
      return err("judgment_cas: payload checkpointVerdicts." & name & " missing (fail-closed)")
    if v.getStr() != CanonicalProofIntegrityVerdicts[i]:
      return err("judgment_cas: payload checkpointVerdicts." & name & "='" & v.getStr() &
        "' deviates from the canonical predicate verdict '" &
        CanonicalProofIntegrityVerdicts[i] & "' (fail-closed)")
  if verdicts.len != CanonicalProofIntegrityCheckpoints.len:
    return err("judgment_cas: payload checkpointVerdicts carries a non-canonical checkpoint (fail-closed)")
  discard needStr("executionEpoch")
  ok(ProofIntegrityCheckpointCount)

func validateD2GoldenPayloadNode*(node: JsonNode): Result[int, string] {.
    raises: [], axiomDecision.} =
  ## Strict validation of a d2_golden judgment projection - kernel 14 runs,
  ## the receipt identity 4 + the 5-fold C1 identity chain. Fail-closed:
  ## schema/verdict/counts exact, theoremIdentity exact, every identity
  ## field 64-hex, executionEpoch 64-hex, EXACT field sets (top level,
  ## receipt, identityChain - an extra field would change the canonical
  ## bytes, fail-closed).
  if node.isNil or node.kind != JObject:
    return err("judgment_cas: judgment payload must be a JSON object (fail-closed)")
  let topError = exactFieldSet(node,
    ["schemaVersion", "verdict", "kernelRunCount", "theoremIdentity",
     "receipt", "identityChain", "executionEpoch"], "top level")
  if topError.len > 0:
    return err(topError)
  template needStr(key: string): string =
    block:
      let v = node{key}
      if v.isNil or v.kind != JString or v.getStr().len == 0:
        return err("judgment_cas: payload field '" & key & "' missing/empty (fail-closed)")
      v.getStr()
  if needStr("schemaVersion") != D2GoldenPayloadSchema:
    return err("judgment_cas: payload schemaVersion is not '" &
      D2GoldenPayloadSchema & "' (fail-closed)")
  let verdict = needStr("verdict")
  if verdict != JudgmentVerdictAcceptAll:
    return err("judgment_cas: payload verdict '" & verdict & "' is not a reusable outcome \u{2014} only " &
      JudgmentVerdictAcceptAll & " is stored or reused (timeout FAIL included, fail-closed)")
  let runs = node{"kernelRunCount"}
  if runs.isNil or runs.kind != JInt or runs.getInt() != D2GoldenKernelRunCount:
    return err("judgment_cas: payload kernelRunCount must be " & $D2GoldenKernelRunCount &
      " (the canonical d2_golden judgment set, fail-closed)")
  if needStr("theoremIdentity") != D2GoldenTheoremIdentity:
    return err("judgment_cas: payload theoremIdentity must be '" &
      D2GoldenTheoremIdentity & "' (fail-closed)")
  template needHexIn(container: JsonNode; key: string): string =
    block:
      let v = container{key}
      if v.isNil or v.kind != JString or not isHexOfLen(v.getStr(), 64):
        return err("judgment_cas: payload field '" & key & "' must be 64 lowercase hex chars (fail-closed)")
      v.getStr()
  let receipt = node{"receipt"}
  if receipt.isNil or receipt.kind != JObject:
    return err("judgment_cas: payload receipt missing (fail-closed)")
  let receiptError = exactFieldSet(receipt,
    ["executableDigest", "inputIdentity", "artifactIdentity",
     "toolchainFingerprint"], "receipt")
  if receiptError.len > 0:
    return err(receiptError)
  for f in ["executableDigest", "inputIdentity", "artifactIdentity", "toolchainFingerprint"]:
    discard needHexIn(receipt, f)
  let chain = node{"identityChain"}
  if chain.isNil or chain.kind != JObject:
    return err("judgment_cas: payload identityChain missing (fail-closed)")
  let chainError = exactFieldSet(chain,
    ["artifact", "execution", "kaa", "decision", "result"], "identityChain")
  if chainError.len > 0:
    return err(chainError)
  for f in ["artifact", "execution", "kaa", "decision", "result"]:
    discard needHexIn(chain, f)
  discard needStr("executionEpoch")
  ok(D2GoldenKernelRunCount)

func validateD2PersistPayloadNode*(node: JsonNode): Result[int, string] {.
    raises: [], axiomDecision.} =
  ## Strict validation of a d2_persist judgment projection - the persistence
  ## LOOP judgment (kernel 1 run + the writer->reader round-trip). Fail-closed:
  ## schema/verdict/counts exact, irHash 64-hex, every canonical loop
  ## checkpoint present and true, executionEpoch 64-hex, EXACT top-level
  ## field set (an extra field would change the canonical bytes, fail-closed).
  if node.isNil or node.kind != JObject:
    return err("judgment_cas: judgment payload must be a JSON object (fail-closed)")
  let topError = exactFieldSet(node,
    ["schemaVersion", "verdict", "kernelRunCount", "theoremIdentity",
     "irHash", "loopCheckpoints", "executionEpoch"], "top level")
  if topError.len > 0:
    return err(topError)
  template needStr(key: string): string =
    block:
      let v = node{key}
      if v.isNil or v.kind != JString or v.getStr().len == 0:
        return err("judgment_cas: payload field '" & key & "' missing/empty (fail-closed)")
      v.getStr()
  if needStr("schemaVersion") != D2PersistPayloadSchema:
    return err("judgment_cas: payload schemaVersion is not '" &
      D2PersistPayloadSchema & "' (fail-closed)")
  let verdict = needStr("verdict")
  if verdict != JudgmentVerdictPersistLoopVerified:
    return err("judgment_cas: payload verdict '" & verdict & "' is not a reusable outcome \u{2014} only " &
      JudgmentVerdictPersistLoopVerified & " is stored or reused (fail-closed)")
  let runs = node{"kernelRunCount"}
  if runs.isNil or runs.kind != JInt or runs.getInt() != D2PersistKernelRunCount:
    return err("judgment_cas: payload kernelRunCount must be " & $D2PersistKernelRunCount &
      " (the canonical d2_persist judgment set, fail-closed)")
  if needStr("theoremIdentity") != D2GoldenTheoremIdentity:
    return err("judgment_cas: payload theoremIdentity must be '" &
      D2GoldenTheoremIdentity & "' (fail-closed)")
  let irHash = node{"irHash"}
  if irHash.isNil or irHash.kind != JString or not isHexOfLen(irHash.getStr(), 64):
    return err("judgment_cas: payload irHash must be 64 lowercase hex chars (fail-closed)")
  let loops = node{"loopCheckpoints"}
  if loops.isNil or loops.kind != JObject:
    return err("judgment_cas: payload loopCheckpoints missing/malformed (fail-closed)")
  for name in CanonicalD2PersistLoopCheckpoints:
    let v = loops{name}
    if v.isNil or v.kind != JBool or not v.getBool():
      return err("judgment_cas: payload loopCheckpoints." & name &
        " missing/false \u{2014} an unverified loop checkpoint is never a reusable judgment (fail-closed)")
  if loops.len != CanonicalD2PersistLoopCheckpoints.len:
    return err("judgment_cas: payload loopCheckpoints carries a non-canonical checkpoint (fail-closed)")
  discard needStr("executionEpoch")
  ok(D2PersistKernelRunCount)

func validateJudgmentPayloadNode*(node: JsonNode): Result[JudgmentMeasuredEvidence, string] {.
    raises: [], axiomDecision.} =
  ## The judgment projection validator DISPATCH - by the payload's own
  ## schemaVersion (each subject owns its evidence minimal set; the s1a
  ## schema keeps its landed shape). An unknown schema is corrupt (fail-closed).
  ## The s1a return type is retained (the only subject with a structured
  ## projection); the extension subjects validate to their canonical counts.
  if node.isNil or node.kind != JObject:
    return err("judgment_cas: judgment payload must be a JSON object (fail-closed)")
  let sv = node{"schemaVersion"}
  if sv.isNil or sv.kind != JString or sv.getStr().len == 0:
    return err("judgment_cas: payload field 'schemaVersion' missing/empty (fail-closed)")
  if sv.getStr() == JudgmentPayloadSchema:
    result = validateS1aJudgmentPayloadNode(node)
  elif sv.getStr() == ProofIntegrityPayloadSchema:
    let r = validateProofIntegrityPayloadNode(node)
    if r.isErr: return err(r.error)
    var empty = JudgmentMeasuredEvidence()
    empty.kernelAcceptCount = 0
    empty.probeCount = r.get
    result = ok(empty)
  elif sv.getStr() == D2GoldenPayloadSchema:
    let r = validateD2GoldenPayloadNode(node)
    if r.isErr: return err(r.error)
    var empty = JudgmentMeasuredEvidence()
    empty.kernelAcceptCount = r.get
    empty.probeCount = 0
    result = ok(empty)
  elif sv.getStr() == D2PersistPayloadSchema:
    let r = validateD2PersistPayloadNode(node)
    if r.isErr: return err(r.error)
    var empty = JudgmentMeasuredEvidence()
    empty.kernelAcceptCount = r.get
    empty.probeCount = 0
    result = ok(empty)
  else:
    return err("judgment_cas: payload schemaVersion '" & sv.getStr() &
      "' is not a known judgment payload schema (fail-closed)")

{.pop.}
