## tools/merge_ruleset_drift_monitor.nim — live GitHub ruleset drift monitor
## for the auto-merge admission authority.
##
## Compares the LIVE state of the repository ruleset "main"
## (repo Archright/Axiom) against the EXPECTED rule set, and prints one
## OK/DRIFT line per rule plus a summary. Any DRIFT -> exit 1; any
## fetch/parse failure -> FAIL (fail-closed, exit 1). PASS is only ever
## the result of the live state matching every expectation.
##
## RULESET IDENTITY (hybrid authority rotation, policy v1.19.0,
## 2026-11-07): the ruleset is identified by NAME RESOLUTION, not by a
## hardcoded numeric id. The pre-rotation constant 20303214 belonged to
## the OLD repository (now <legacy-repo>) and 404s under the
## recreated repository — the GPA L2 leg and this monitor's default live
## fetch would have failed closed on the stale id. Resolution semantics
## (identical in the GPA workflow and landing_observe.sh — one judgment
## meaning across Nim/YAML/Shell):
##   - input: the COMPLETE paginated ruleset list
##     (GET repos/<repo>/rulesets?includes_parents=true, all pages);
##     an incomplete page run is UNKNOWN, never an empty result;
##   - selection conditions (all): name == "main" AND enforcement ==
##     "active" AND target == "branch" AND source is REPOSITORY level
##     (== the repo's own full name — org rulesets excluded) AND the
##     detail's conditions target refs/heads/main AND the
##     required_status_checks configuration matches the policy-derived
##     expected context set (app-level producer control included);
##   - cross-validation: the ruleset_id appears in the
##     GET repos/<repo>/rules/branches/main response;
##   - verdict: exactly 1 match -> resolved; 0 or 2+ -> fail-closed
##     (DRIFT — the admission surface is absent or ambiguous);
##     fetch failure / incomplete pagination -> UNKNOWN (explicitly
##     labelled, distinct from a zero-match REJECTED).
## The m7 canary guard (tools/ci/m7_canary_drill.sh) is deliberately
## EXEMPT from this dynamic resolution: its PROD_RULESET_ID is a Trust
## Anchor constant (27097366) — a canary must never discover its own
## protection target at runtime.
##
## EXPECTED ruleset semantics (binding): the ruleset is the merge-admission
## authority surface for refs/heads/main. It must enforce, per the
## auto-merge trust-surface policy — config/policy/merge_admission.json
## (the MACHINE-READABLE NORMATIVE SSOT; ADR-0035 records the rationale) and
## the derived identity mirror in src/cli/merge_cli.nim (RequiredChecks /
## RequiredWorkflowIds):
##   - merge_queue                with parameters.merge_method == "MERGE"
##                                (the automatic landing path);
##   - required_status_checks     EXACTLY the policy-derived context set —
##                                (ADR-0035 recorded the LIVE three,
##                                2026-10-21; the 2026-11-17 ruleset
##                                27097366 carries 6 contexts — the set is
##                                policy-derived, never hardcoded here):
##                                  "admission-check"     = merge eligibility
##                                    / trust-boundary verdict (produced by
##                                    the repository-native orchestrator
##                                    .github/workflows/admission-gate-v2.yml —
##                                    requiredWorkflowDetection.repositoryId
##                                    1454952493, expected source App
##                                    5795152 (axiom-admission-verifier) — see
##                                    the policy SSOT's
##                                    requiredWorkflowDetection);
##                                  "bsec-integrity"      = record integrity
##                                    of the D2 verdict protocol
##                                    (derived == recorded == ledger heads)
##                                    ONLY — never a verdict GO.
##                                The expected set is DERIVED from the policy
##                                SSOT (requiredValidations[].job UNION
##                                requiredWorkflowDetection.verdictJob) — never
##                                hardcoded here — so the monitor, the policy
##                                and the compile-time constants are checked
##                                against ONE source. Fail-closed on the
##                                ABSENCE of any expected context and on any
##                                unexpected extra context ("exactly these");
##   - pull_request               with required_approving_review_count == 0
##                                (zero approving count is intentional: the
##                                adopted policy requires no review-based
##                                human gate);
##   - merge_queue                with parameters.grouping_strategy ==
##                                "ALLGREEN" — every required check in the
##                                group must be GREEN (ADR-0032 (e) policy
##                                layer; HEADGREEN is forbidden because a
##                                group > 1 would make the (B, H_PR)
##                                certification subject partial).
##
## APP-LEVEL PRODUCER CONTROL (part of expectation 2): every required-status-
## checks entry must carry the App id the policy declares for THAT context —
## requiredCheckSources.byContext[context], else requiredCheckSources.default,
## else the legacy GitHub Actions App id 15368. Policy v1.24.0 (free-authority
## migration) assigns `admission-check` to the independent verifier App
## 5795152 while the remaining contexts stay on the Actions app. The control
## is the platform's app-level producer gate — only a check-run produced by
## the expected App can satisfy such a context. It does NOT close the
## within-Actions same-name residual for the remaining contexts (a PR-side
## workflow may define a job with the same name); that residual is closed on
## the Axiom side by the policy SSOT's recorded workflow-identity bindings
## (requiredValidations path + job) — a RECORDED mirror for judgment
## reference, NOT a merge-time re-verification (P12 delegation retained: the
## admission predicate deliberately does not collect check-runs nor re-verify
## producer identity — ADR-0025 Amendment B / ADR-0035 §1).
##
## THREE LEGS (ADR-0035 §3 — three copies of one fact are not an SSOT; the
## monitor is the three-way checker):
##   leg 1  policy <-> constants  (STATIC; no credential): the compiled-in
##          RequiredChecks / RequiredWorkflowIds of src/cli/merge_cli.nim must
##          equal the policy-derived expectation set and the policy's
##          requiredValidations bindings — DUAL-SHAPE (v1.19.1): on the
##          binding axis BOTH sides declare, workflowPath (v1.19.0) or the
##          legacy integer workflowId; a shape mismatch between the sides is
##          DRIFT, never a cross-shape misparse. Always performed.
##   leg 2  policy <-> live ruleset (read via the native GitHub client; the
##          job's own GITHUB_TOKEN suffices — measured 2026-10-21, run
##          39603184495: ruleset drift 4/4 PASS with that token): the four
##          normative expectations above.
##   leg 3  policy <-> live producer (--observe-sha <sha>; checks:read): the
##          check-runs of an observed SHA must carry every expected context,
##          each produced by the expected App (id/slug). A context with NO
##          check-run produced by the expected app -> DRIFT; same-name runs
##          from other apps are ignored (identity, not array order). A
##          context with no check-run of that name at the observed SHA ->
##          DRIFT (missing != clean).
## A leg that could not be performed is reported as NOT PERFORMED with its
## reason — explicitly, never silently skipped. By default an unperformable
## leg 2 is a FAIL (fail-closed); --allow-unavailable-ruleset downgrades it
## to an explicitly-labelled DEGRADED MODE in which leg 3 (and leg 1) decide
## the verdict.
##
## FOURTH LEG — THE READ-ONLY BYPASS OBSERVABLE (leg 4, --observe-bypasses):
## a landing whose rule-suites `result` is `bypass` must be accompanied by a
## FAILED App-5795152 `admission-check` on that landing's pull request head;
## a bypass landing with a SUCCESSFUL App check is DRIFT.
##
## WHY THE PR HEAD AND NOT THE MERGE COMMIT (measured 2026-11-25, read-only
## probe of 358 rule-suites entries / 26 bypass landings): the App-5795152
## `admission-check` is published on the PULL-REQUEST HEAD SHA, never on the
## merge commit. Across the measured month EVERY bypass landing (26/26) has
## an ABSENT App check at its merge commit, while the same 26 landings split
## 18 failure / 1 success / 3 NULL(in-progress) / 4 ABSENT at the PR head.
## A merge-commit-scoped predicate would therefore report UNATTRIBUTED for
## every bypass landing — a constant, i.e. no signal at all. The 214 PASS
## landings that DO carry a merge-commit App check are the merge-queue path
## (the App runs on the merge-group commit); a bypass landing never enters
## the queue, so it never gets one. The attribution surface is thus the PR
## head, reached via GET commits/<sha>/pulls (read-only).
##
## THE OUTCOME SET IS ENUMERATED, NOT COLLAPSED (success/failure/ABSENT are
## three different facts):
##   failure    -> EXPECTED  the bypass was used BECAUSE the gate refused;
##   success    -> DRIFT     the gate passed yet the ruleset was bypassed —
##                           a shape that should be impossible;
##   ABSENT     -> UNATTRIBUTED, reported separately and NEVER folded into
##                           either verdict (no check was published, so the
##                           two-valued predicate has no subject);
##   null (any other non-terminal/unknown conclusion, e.g. in_progress) ->
##               UNATTRIBUTED too, for the same reason: an unfinished check
##               is not a verdict.
## A landing whose ruleset `result` is `pass` or `fail` is NOT a bypass
## landing: it is counted and stays QUIET (no line, no finding) — the leg
## must not fire on ordinary traffic.
##
## THIS IS A READ-ONLY INVARIANT. It asserts on rule-suites `result` + the
## App check conclusion — both readable with `administration: read` /
## `checks: read` (measured). It CANNOT assert on the ruleset's actor-level
## bypass field: that field is returned only to callers holding ruleset WRITE
## access, and GitHub Actions `permissions:` has no `administration` scope at
## all, so a non-admin watcher never receives it. Asserting on its absence
## would be theatre (AGENTS.md §0.9) — WHO bypassed is therefore permanently
## outside this monitor's reach; only THAT a bypass occurred, and whether the
## App gate agreed, is inside it.
##
## DRIFT DETECTION IS NOT MERGE-TIME ENFORCEMENT: this monitor is post-hoc
## monitoring (ADR-0035 §4). Merge-time enforcement stays with the platform
## (the repository ruleset's required status checks; the org ruleset's
## sha-pinned workflows rule is retired with the org rulesets — deleted
## 2026-11-17, ADR-0041). The monitor never blocks a merge and never mutates any
## GitHub state — it only GETs and judges.
##
## NOT expectations (semantics fix 2026-10-12 — parameter-role table in
## docs/spec/github_delegation_residuals.md R2): max_entries_to_build (the
## concurrent check/build throttle for merge_group webhooks — NOT a
## group-size guarantee) and max_entries_to_merge (upper bound on PRs merged
## together). Neither carries the ALLGREEN + 1:1 policy: the 1:1 shape is
## enforced structurally — merge_group event parent relation, PR identity,
## candidate-tree equivalence — never by these config values. Configuration
## monitoring is NOT shape enforcement (authority layering,
## docs/agents/rules_workflow.md: "Never describe both as the same
## boundary").
##
## WHY require_code_owner_review is NOT an expectation (adopted policy
## 2026-09-30, "Axiom-controlled auto-land exclusion"): the org has exactly
## one human — the author is the sole architect — so any required review
## (code-owner or otherwise) would be a self-approval deadlock. The
## platform therefore keeps require_code_owner_review == false: normal PRs
## land through GitHub's merge queue + the `admission-check` required status
## check, while trust-surface PRs are routed to human manual merge.
## Independent third-party approval was never a documented policy
## requirement; the live `false` value is the adopted state, not drift.
##
## LATENT require_extra_approval_for_unattributed_changes (documentation only
## 2026-09-30 — deliberately NOT one of the monitor's expectations): the live ruleset
## also carries require_extra_approval_for_unattributed_changes == true, which is inert at
## required_approving_review_count == 0. Official semantics (GitHub
## Docs, "Available rules for rulesets"): when a pull request isn't attributed
## to a person, "the ruleset requires one more approval than the number you
## configured" and "This setting has no effect if the ruleset requires zero
## approvals" (https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets).
## CAUTION: if required_approving_review_count is ever deliberately raised to
## >= 1, this flag silently activates — unattributed commits (our CI/agent
## commits are authored "Axiom Agent <axiom@axiom.dev>") would need +1 approval
## and could auto-stall landings. Any change that raises the count must revisit
## this flag in the same change.
##
## NOTE: expectations track the ADOPTED policy — never the live state. If a
## second architect ever exists, ADR-0024's switch clause would re-introduce
## code-owner enforcement; re-adding require_code_owner_review == true here
## would then be a deliberate, policy-driven expectation change, not a fix
## to match live state.
##
## Live state is fetched with the native GitHub client only:
##   gh api --paginate --slurp "repos/Archright/Axiom/rulesets?includes_parents=true&per_page=100"
##   gh api repos/Archright/Axiom/rulesets/<resolved-id>   (per-candidate detail)
##   gh api repos/Archright/Axiom/rules/branches/main      (cross-validation)
## (credential contract — M7 no-fallback, docs/spec/diagnostic_execution_delegation.md
## §4: AXIOM_DIAG_TOKEN, when explicitly set, is injected as GH_TOKEN and used for
## the fetch — in the delegated workflow this is the in-job minted read-only
## installation token. AXIOM_DIAG_STRICT=1 refuses the `gh auth` fallback
## (operator PAT) — fail closed. Without strict mode the `gh auth` fallback stays
## but its source is printed (never silent). Explicitly provisioned secrets only —
## no credential discovery, AGENTS.md §2.4).
##
## CLI:
##   nim c -r tools/merge_ruleset_drift_monitor.nim \
##       [--ruleset-file <path>] [--policy-file <path>] \
##       [--merge-cli-source <path>] [--repo <owner/repo>] \
##       [--ruleset-id <id>] [--observe-sha <sha>] [--allow-unavailable-ruleset]
## --ruleset-file reads a ruleset JSON from disk (offline runs / fixtures);
## the default is a live name resolution (see RULESET IDENTITY above) of the
## repository ruleset "main" via `gh api` (paginated list + per-candidate
## detail + rules/branches/main cross-validation). --ruleset-id overrides the
## resolution and fetches that exact id (operator pin / reproduction).
## --policy-file selects the policy SSOT the expected context set is derived
## from (default: config/policy/merge_admission.json, resolved relative to the
## working directory — the same CWD-relative resolution the admission
## predicate uses for its trust-surface load).
## --merge-cli-source selects the compiled-in constant mirror leg 1 compares
## the policy against (default: src/cli/merge_cli.nim).
## --observe-sha enables leg 3 (the producer observation) on that SHA.
## --observe-bypasses enables leg 4 (the read-only bypass observable): it
## reads GET repos/<repo>/rulesets/rule-suites?ref=refs/heads/main&time_period=
## <period> and, for every landing whose `result` is `bypass`, attributes the
## App-5795152 `admission-check` conclusion from the landing's PR head. See
## the FOURTH LEG section above for the enumerated outcomes.
## --time-period selects the rule-suites window (default: day; GitHub accepts
## day|week|month).
## --allow-unavailable-ruleset downgrades an unperformable live ruleset read
## to an explicitly-labelled DEGRADED MODE instead of a hard failure.
## Exit codes: 0 = all performed legs hold, 1 = drift or fetch/parse failure.
## Leg 4 contributes to exit 1 on DRIFT only (a bypass landing whose App check
## SUCCEEDED). UNATTRIBUTED is reported but never fails the run: no verdict
## exists to contradict the gate, and failing on it would make the leg red on
## every landing whose check had not finished — a false alarm, not a signal.

import std/[algorithm, json, os, osproc, sets, strutils]
import api/tools_facade

const
  DefaultRulesetRepo* = "Archright/Axiom"
  ## The merge-admission ruleset NAME — the resolution key (hybrid authority
  ## rotation, policy v1.19.0, 2026-11-07). The pre-rotation numeric constant
  ## 20303214 belonged to the OLD repository (preserved as
  ## <legacy-repo>) and 404s under the recreated repository; the
  ## live id is discovered per run by resolveMainRuleset (27097366 as
  ## measured 2026-11-17 — the observed-at record lives in the policy SSOT,
  ## not in this code; 26702792·26996019·24233738 are historical ids).
  DefaultRulesetName* = "main"
  ## The default branch whose rules the resolved ruleset must target
  ## (cross-validation endpoint: repos/<repo>/rules/branches/main).
  DefaultBranchName* = "main"
  ## The merge-queue head_branch prefix. A landed merge commit's check-suite
  ## `head_branch` is `gh-readonly-queue/<base>/...` while the queue ref exists;
  ## after landing the ref is deleted and the field commonly reads null. The
  ## landing-mode observation therefore classifies only positive evidence and
  ## reports UNKNOWN otherwise — a two-way "prefix => queue else direct" rule is
  ## unsound (a direct merge may carry zero suites, and a null head_branch is
  ## the post-deletion norm, not a direct-merge signal).
  QueueBranchPrefix* = "gh-readonly-queue/"
  ## The normative policy SSOT the expected context set is derived from.
  DefaultPolicyPath* = "config/policy/merge_admission.json"
  ## The compiled-in constant mirror the policy is compared against
  ## (src/cli/merge_cli.nim RequiredChecks / RequiredWorkflowIds).
  DefaultMergeCliSource* = "src/cli/merge_cli.nim"
  ## The GitHub Actions App id — the DEFAULT app-level producer control
  ## carried by required_status_checks entries of the live ruleset
  ## (measured 2026-10-21: integration_id 15368 on all three contexts). It is
  ## NOT a policy value: it identifies the PRODUCING APP, not a
  ## repository-owned rule. Since policy v1.24.0 the policy SSOT MAY override
  ## the expected producer per context (requiredCheckSources.byContext) — the
  ## independent verifier App owns the `admission-check` context after the
  ## free-authority migration. An absent map keeps the legacy expectation
  ## (every context from the Actions app), so older policies are judged on
  ## their own shape rather than misread.
  ExpectedActionsAppId* = 15368
  ## Actionable guidance printed whenever any expectation drifts: until the
  ## ruleset matches EXPECTED, trust-surface PRs must not ride the
  ## auto-merge queue — they are merged by humans.
  # <!-- monitor-purity:begin --> operator remediation string — legitimate
  # mention of the manual-merge command; the monitor itself only GETs
  SuggestionText* =
    "SUGGESTION: ruleset drift — trust-surface PRs must stay out of the " &
    "auto-merge queue until the ruleset matches EXPECTED; merge them " &
    "manually: `gh pr merge <N> --disable-auto` (see docs/agents/operations.md)"
  # <!-- monitor-purity:end -->
  ## Leg 4's finding guidance. Deliberately NOT the ruleset SuggestionText: a
  # <!-- monitor-purity:begin --> bypass observation is about a past landing,
  # not the current ruleset shape — reusing the manual-merge advice here would
  # be misdirection. No mutation verb: the monitor only GETs.
  BypassSuggestionText* =
    "SUGGESTION: a bypass landing carried a PASSING admission-check — the App " &
    "gate agreed with a landing the ruleset did not admit. Investigate whether " &
    "the ruleset was bypassed while the check was green (actor-level bypass " &
    "data is NOT readable with this credential tier — see the leg-4 header)"
  # <!-- monitor-purity:end -->
  ## Total number of EXPECTED ruleset expectations judged by
  ## judgeRulesetDrift. The unparsable-structure path reports 0 against this
  ## total, so the expectation count cannot silently rot.
  NumExpectations = 4
  ## The context whose producing-App verdict leg 4 attributes. It is the
  ## policy SSOT's requiredWorkflowDetection.verdictJob in the shipped policy;
  ## leg 4 reads the LIVE policy for it (see bypassVerdictContext) and falls
  ## back to this literal only when the policy carries no verdictJob — an
  ## unreadable policy is a caller failure, not a silent default.
  DefaultVerdictContext* = "admission-check"
  ## Default rule-suites window for leg 4. `day` keeps a scheduled run inside
  ## the workflow's timeout; an operator widens it with --time-period.
  DefaultTimePeriod* = "day"

type
  DriftResult* = object
    ok*: bool
    lines*: seq[string]   ## per-rule OK/DRIFT lines, fixed judgment order
    summary*: string      ## one-line summary ("<holds>/<NumExpectations>
                          ## expectations hold")
    suggestion*: string   ## non-empty iff ok == false

  ## One required_status_checks entry of the live ruleset — the context name
  ## plus the producing App id (integration_id). integrationId == -1 means
  ## the entry carried no integration_id (older response shape).
  StatusEntry* = object
    context*: string
    integrationId*: int

  ## Outcome of the name-based ruleset resolution (hybrid authority
  ## rotation, policy v1.19.0). UNKNOWN is a distinct verdict from REJECTED:
  ## an unreadable/incomplete observation can never be read as "no ruleset
  ## matches" (missing != clean — the same fail-closed distinction the
  ## producer observation makes).
  RulesetResolutionStatus* = enum
    rrsResolved   ## exactly one ruleset satisfies every selection condition
    rrsRejected   ## zero or 2+ matches — fail-closed (absent or ambiguous)
    rrsUnknown    ## the observation itself is unusable (fetch failure /
                  ## incomplete pagination / unparsable payload)

  ## The resolution verdict: `rulesetId`/`detail` are valid iff
  ## status == rrsResolved; `lines` always carry the explicit per-stage
  ## reasoning (never silent).
  RulesetResolution* = object
    status*: RulesetResolutionStatus
    rulesetId*: int
    detail*: JsonNode
    lines*: seq[string]

  ## One per-candidate ruleset detail as fetched at the I/O boundary. `body`
  ## is valid iff ok (the fetch result text parsed; parsing happens at the
  ## boundary so the pure core never raises).
  RulesetDetailFetch* = object
    id*: int
    ok*: bool
    body*: JsonNode

  ## The identity-binding axis of ONE side of the policy <-> constants
  ## mirror (dual-shape, monitor v1.19.1, 2026-11-07). The hybrid authority
  ## rotation lands in two steps — the judge's monitor first, the constants
  ## second — so between the landings the BASE tree carries a v1.19.0
  ## monitor over legacy constants, and the standing monitor must adjudicate
  ## BOTH shapes coherently instead of misparsing the legacy tuple
  ## initializer (the misparse paired ADJACENT job names — bsec-integrity@
  ## debt-registry-gate — and self-test-failed the driver: PR #6 run
  ## 42359181261, L4 known-good rc=1).
  WorkflowBindingKind* = enum
    wbkUnreadable  ## neither binding axis detected — fail-closed
    wbkLegacyInt   ## (jobName, workflowId: int) — the pre-rotation axis
    wbkPath        ## (jobName, workflowPath: string) — the v1.19.0 axis

  ## Shape-tagged identity bindings of one mirror side. Exactly the seq
  ## matching `kind` is populated; the other stays empty.
  WorkflowBindings* = object
    kind*: WorkflowBindingKind
    legacyInt*: seq[tuple[jobName: string, workflowId: int]]
    paths*: seq[tuple[jobName: string, workflowPath: string]]

  ## The attributed App-gate verdict of ONE bypass landing (leg 4). The
  ## enumerated outcomes are deliberately NOT a bool: `success` and `failure`
  ## are verdicts, `ABSENT`/`OTHER` are the absence of one, and collapsing
  ## the absence into "not success" is exactly the fail-open shape the leg
  ## exists to prevent.
  BypassAttribution* = enum
    baFailure      ## EXPECTED — the gate refused, so the bypass is explained
    baSuccess      ## DRIFT — the gate passed yet the ruleset was bypassed
    baAbsent       ## UNATTRIBUTED — no App check published for the landing
    baOther        ## UNATTRIBUTED — a non-terminal/unknown conclusion
                   ## (in_progress, neutral, cancelled, ...) is not a verdict

  ## One bypass landing with its attribution. `attribution` is valid iff the
  ## PR head was reachable and its check-runs read completely; otherwise
  ## `note` carries the explicit reason and the landing is UNATTRIBUTED.
  BypassLanding* = object
    afterSha*: string
    pushedAt*: string
    actorName*: string
    attribution*: BypassAttribution
    note*: string           ## non-empty iff the attribution is UNATTRIBUTED

# ---------------------------------------------------------------------------
# Pure core
# ---------------------------------------------------------------------------

func firstLine(text: string): string {.raises: [].} =
  ## Pure: the first non-empty line of `text` (single-line rendering of a
  ## multi-line tool error — the messages are embedded in one output line).
  for ln in text.splitLines():
    let s = ln.strip()
    if s.len > 0:
      return s
  ""

func child(node: JsonNode; key: string): JsonNode {.raises: [].} =
  ## Non-raising field access: nil when `node` is not an object or `key` is
  ## absent. std/json `[]`(name) raises KeyError, which the {.raises: [].}
  ## contract forbids, so the object's own pairs iterator is used.
  if node.isNil or node.kind != JObject:
    return nil
  for k, v in node:
    if k == key:
      return v
  nil

func ruleOfType*(ruleset: JsonNode; ruleType: string): JsonNode {.raises: [].} =
  ## Pure: the first ruleset rule whose `type` equals `ruleType`, else nil.
  let rules = child(ruleset, "rules")
  if rules.isNil or rules.kind != JArray:
    return nil
  for r in rules:
    if r.kind != JObject:
      continue
    let t = child(r, "type")
    if not t.isNil and t.kind == JString and t.getStr() == ruleType:
      return r
  nil

func statusEntries*(params: JsonNode): seq[StatusEntry] {.raises: [].} =
  ## Pure: the required_status_checks entries with their producing App id.
  ## Live entries are objects {"context": ..., "integration_id": ...}; older
  ## responses use plain strings (no App id -> -1). Missing/malformed -> @[].
  let arr = child(params, "required_status_checks")
  result = @[]
  if arr.isNil or arr.kind != JArray:
    return
  for e in arr.items:
    if e.isNil:
      continue
    if e.kind == JString:
      result.add(StatusEntry(context: e.getStr(), integrationId: -1))
    elif e.kind == JObject:
      let c = child(e, "context")
      if not c.isNil and c.kind == JString:
        var iid = -1
        let i = child(e, "integration_id")
        if not i.isNil and i.kind == JInt:
          iid = i.getInt()
        result.add(StatusEntry(context: c.getStr(), integrationId: iid))

func statusContexts*(params: JsonNode): seq[string] {.raises: [].} =
  ## Pure: all required_status_checks contexts, in live order. Live entries
  ## are objects {"context": ..., "integration_id": ...}; older responses use
  ## plain strings — both shapes are collected. Missing/malformed -> @[].
  for e in statusEntries(params):
    result.add(e.context)

func hasStatusContext*(params: JsonNode; ctx: string): bool {.raises: [].} =
  ## Pure: does parameters.required_status_checks contain `ctx`? Retained
  ## helper — shape handling lives in statusEntries; the drift judgment
  ## itself uses the context set for the exact-set expectation.
  for c in statusContexts(params):
    if c == ctx:
      return true
  false

func expectedStatusContexts*(policy: JsonNode): seq[string] {.raises: [].} =
  ## Pure: the NORMATIVE required-check context set derived from the policy
  ## SSOT (config/policy/merge_admission.json v1.15.0, ADR-0035):
  ##   requiredValidations[].job  UNION  requiredWorkflowDetection.verdictJob
  ## The union is the point: the repo-native producers are recorded as
  ## requiredValidations entries (path + workflowId + job), while the
  ## repository-native orchestrator (the 'admission-check' context
  ## producer, repository id 1454952493) is recorded as
  ## requiredWorkflowDetection (repository id + path + verdictJob) — the
  ## callee admission-check.yml (workflowId 365692388) never emits a
  ## check-run named 'admission-check', so it is not (and must not be) a
  ## requiredValidations entry.
  ## Result: byte-sorted, duplicate-free. Empty = the policy carries no
  ## expectation — the caller fails closed (an empty expectation set would
  ## trivially "match" any live set).
  var seen = initHashSet[string]()
  var contexts: seq[string] = @[]
  let rv = child(policy, "requiredValidations")
  if not rv.isNil and rv.kind == JArray:
    for entry in rv.items:
      if entry.isNil or entry.kind != JObject:
        continue
      let job = child(entry, "job")
      if not job.isNil and job.kind == JString and job.getStr().len > 0:
        if job.getStr() notin seen:
          seen.incl(job.getStr())
          contexts.add(job.getStr())
  let rwd = child(policy, "requiredWorkflowDetection")
  if not rwd.isNil and rwd.kind == JObject:
    let vj = child(rwd, "verdictJob")
    if not vj.isNil and vj.kind == JString and vj.getStr().len > 0:
      if vj.getStr() notin seen:
        seen.incl(vj.getStr())
        contexts.add(vj.getStr())
  contexts.sort()
  contexts

type
  CheckSource* = tuple[context: string, appId: int]
    ## The expected PRODUCING APP of one required-check context. The policy
    ## SSOT carries the authority (requiredCheckSources); this is the
    ## compiled/parsed projection the judgments consume.

func expectedCheckSourceId*(policy: JsonNode; context: string): int {.raises: [].} =
  ## Pure: the expected producing App id for one context.
  ##   requiredCheckSources.byContext[context]  (explicit override)
  ##   requiredCheckSources.default             (policy-wide default)
  ##   ExpectedActionsAppId                     (legacy policy shape, 15368)
  ## The fallback is deliberate and bounded: a policy that predates v1.24.0
  ## carries no map and is judged on ITS OWN shape (all contexts from the
  ## Actions app) — never silently reinterpreted as the new authority. Once
  ## the map exists, a missing per-context override means the DEFAULT, not
  ## the platform constant.
  let rcs = child(policy, "requiredCheckSources")
  if not rcs.isNil and rcs.kind == JObject:
    let byCtx = child(rcs, "byContext")
    if not byCtx.isNil and byCtx.kind == JObject:
      let v = child(byCtx, context)
      if not v.isNil and v.kind == JInt:
        return v.getInt()
    let dflt = child(rcs, "default")
    if not dflt.isNil and dflt.kind == JInt:
      return dflt.getInt()
  ExpectedActionsAppId

func expectedCheckSources*(policy: JsonNode;
                           contexts: seq[string]): seq[CheckSource] {.raises: [].} =
  ## Pure: the per-context expected producer list of the policy-derived
  ## expectation set. Always the same length/order as `contexts`; the
  ## judgments consume this instead of hardcoding the Actions app.
  for c in contexts:
    result.add((context: c, appId: expectedCheckSourceId(policy, c)))

func sourceFor*(sources: seq[CheckSource]; context: string;
                fallback: int = ExpectedActionsAppId): int {.raises: [].} =
  ## Pure: the expected producer for `context` in a projected source list.
  ## An EMPTY list is the legacy shape (all contexts from the Actions app);
  ## a non-empty list that lacks the context is a caller defect, and the
  ## fail-closed fallback is the platform constant — never an assumption
  ## that the context is unconstrained.
  for s in sources:
    if s.context == context:
      return s.appId
  fallback

func contextList(contexts: seq[string]): string {.raises: [].} =
  ## Pure: render an expectation set for a message.
  if contexts.len == 0:
    "<empty>"
  else:
    "{" & contexts.join(", ") & "}"

# ---------------------------------------------------------------------------
# Ruleset name resolution (hybrid authority rotation, policy v1.19.0)
# ---------------------------------------------------------------------------

func flattenRulesetPages*(pages: JsonNode): seq[JsonNode] {.raises: [].} =
  ## Pure: the ruleset entries of a paginated list read. Accepts both shapes
  ## the boundary can produce: a flattened array of rule objects, or the
  ## `gh api --paginate --slurp` array-of-pages (array of arrays). Any other
  ## shape -> @[] (the caller treats a non-array payload as UNKNOWN, never
  ## as an empty list — incomplete != empty).
  if pages.isNil or pages.kind != JArray:
    return
  for e in pages.items:
    if e.isNil:
      continue
    if e.kind == JObject:
      result.add(e)
    elif e.kind == JArray:
      for inner in e.items:
        if not inner.isNil and inner.kind == JObject:
          result.add(inner)

func listLevelMatch*(entry: JsonNode; repoFullName: string): bool {.raises: [].} =
  ## Pure: the LIST-level selection conditions — name == "main" AND
  ## enforcement == "active" AND target == "branch" AND source is
  ## REPOSITORY level (== the repository's own full name; org-level
  ## rulesets carry the bare org name and are excluded).
  if entry.isNil or entry.kind != JObject:
    return false
  let name = child(entry, "name")
  let enf = child(entry, "enforcement")
  let tgt = child(entry, "target")
  let src = child(entry, "source")
  if name.isNil or name.kind != JString or name.getStr() != DefaultRulesetName:
    return false
  if enf.isNil or enf.kind != JString or enf.getStr() != "active":
    return false
  if tgt.isNil or tgt.kind != JString or tgt.getStr() != "branch":
    return false
  if src.isNil or src.kind != JString or src.getStr() != repoFullName:
    return false
  true

func listLevelCandidateIds*(pages: JsonNode; repoFullName: string): seq[int] {.raises: [].} =
  ## Pure: the ids of the list-level candidates (name/enforcement/target/
  ## source) of a paginated ruleset read — the ids whose details the I/O
  ## boundary must fetch before the full resolution verdict can run.
  for e in flattenRulesetPages(pages):
    if listLevelMatch(e, repoFullName):
      let rid = child(e, "id")
      if not rid.isNil and rid.kind == JInt:
        result.add(rid.getInt())

func conditionsTargetMain*(detail: JsonNode): bool {.raises: [].} =
  ## Pure: does the ruleset DETAIL's conditions target refs/heads/main?
  ## The ref_name include list must carry the default-branch token
  ## ("~DEFAULT_BRANCH") or the literal ref ("refs/heads/main") — both
  ## denote refs/heads/main while main is the default branch. A missing or
  ## differently-scoped conditions block fails the condition (fail-closed:
  ## the selection must observe its target, never assume it).
  if detail.isNil or detail.kind != JObject:
    return false
  let cond = child(detail, "conditions")
  if cond.isNil or cond.kind != JObject:
    return false
  let refName = child(cond, "ref_name")
  if refName.isNil or refName.kind != JObject:
    return false
  let incl = child(refName, "include")
  if incl.isNil or incl.kind != JArray:
    return false
  for t in incl.items:
    if not t.isNil and t.kind == JString and
        (t.getStr() == "~DEFAULT_BRANCH" or t.getStr() == "refs/heads/main"):
      return true
  false

func requiredChecksMatchPolicy*(detail: JsonNode;
                                expectedContexts: seq[string];
                                sources: seq[CheckSource] = @[]): bool {.raises: [].} =
  ## Pure: does the ruleset DETAIL's required_status_checks configuration
  ## match the policy-derived expectation — the exact context set AND the
  ## app-level producer control on every entry (the per-context expected
  ## source when the policy carries requiredCheckSources, else the legacy
  ## Actions app)? This is the same judgment expectation 2 of
  ## judgeRulesetDrift makes; the resolution runs it as a SELECTION
  ## condition (the resolved ruleset is THE admission surface, so a drifted
  ## configuration is a failed selection, judged below as DRIFT).
  let rsc = ruleOfType(detail, "required_status_checks")
  if rsc.isNil:
    return false
  var entries: seq[StatusEntry] = @[]
  let params = child(rsc, "parameters")
  if not params.isNil:
    entries = statusEntries(params)
  if entries.len != expectedContexts.len:
    return false
  var seen = initHashSet[string]()
  for e in entries:
    if e.context notin expectedContexts:
      return false
    if e.integrationId != sourceFor(sources, e.context):
      return false
    seen.incl(e.context)
  seen.len == expectedContexts.len

func branchRulesMentionRuleset*(branchRules: JsonNode; rulesetId: int): bool {.raises: [].} =
  ## Pure: does the rules/branches/main response (the merged rule list of
  ## every ruleset applying to that branch) mention the ruleset id — the
  ## cross-validation that the resolved ruleset actually applies to
  ## refs/heads/main?
  if branchRules.isNil or branchRules.kind != JArray:
    return false
  for r in branchRules.items:
    if r.isNil or r.kind != JObject:
      continue
    let rid = child(r, "ruleset_id")
    if not rid.isNil and rid.kind == JInt and rid.getInt() == rulesetId:
      return true
  false

func resolveMainRuleset*(pages: JsonNode; complete: bool;
                         details: seq[RulesetDetailFetch];
                         branchRules: JsonNode;
                         expectedContexts: seq[string];
                         repoFullName: string;
                         sources: seq[CheckSource] = @[]): RulesetResolution {.raises: [].} =
  ## Pure: the name-resolution verdict (RULESET IDENTITY semantics above).
  ## Deterministic stage order — incomplete pagination -> unparsable list ->
  ## list-level candidates -> per-candidate detail availability -> full
  ## selection conditions -> branch cross-validation -> count verdict.
  ## Every stage's outcome is recorded in `lines` explicitly.
  template unknown(reason: string) =
    result.status = rrsUnknown
    result.lines.add("UNKNOWN ruleset resolution: " & reason)
  template rejected(reason: string) =
    result.status = rrsRejected
    result.lines.add("REJECTED ruleset resolution: " & reason)

  if not complete:
    unknown("ruleset list pagination is INCOMPLETE — no judgment is possible " &
      "(an incomplete read is never an empty result)")
    return
  if pages.isNil or pages.kind != JArray:
    unknown("ruleset list payload is unparsable (not a JSON array)")
    return
  let entries = flattenRulesetPages(pages)
  result.lines.add("ruleset list: " & $entries.len & " entr" &
    (if entries.len == 1: "y" else: "ies") & " read (complete)")

  # stage 1 — list-level candidates
  let candIds = listLevelCandidateIds(pages, repoFullName)
  if candIds.len == 0:
    rejected("zero list-level candidates (name=\"" & DefaultRulesetName &
      "\", enforcement=active, target=branch, source=" & repoFullName &
      ") — the admission ruleset is ABSENT")
    return
  var candTexts: seq[string] = @[]
  for cid in candIds:
    candTexts.add($cid)
  result.lines.add("list-level candidates: " & candTexts.join(", "))

  # stage 2 — every candidate's detail must be readable (else UNKNOWN)
  for cid in candIds:
    var found = false
    for d in details:
      if d.id == cid:
        found = true
        if not d.ok or d.body.isNil:
          unknown("ruleset detail fetch failed for candidate " & $cid &
            " — the selection conditions cannot be evaluated")
          return
        break
    if not found:
      unknown("ruleset detail missing for candidate " & $cid &
        " — the selection conditions cannot be evaluated")
      return

  # stage 3 — the detail-level selection conditions (conditions + policy
  # check) on each candidate; the branch cross-validation runs only for the
  # survivors and its READ AVAILABILITY is checked first — an unavailable
  # cross-validation is UNKNOWN (could not confirm), distinct from an id
  # absent from the response (excluded).
  var conditional: seq[RulesetDetailFetch] = @[]
  for cid in candIds:
    for d in details:
      if d.id != cid:
        continue
      if not conditionsTargetMain(d.body):
        result.lines.add("candidate " & $cid & ": conditions do not target " &
          "refs/heads/main — excluded")
      elif not requiredChecksMatchPolicy(d.body, expectedContexts, sources):
        result.lines.add("candidate " & $cid & ": required_status_checks " &
          "!= policy expectation " & contextList(expectedContexts) &
          " — excluded (drift; judged in detail by the ruleset leg)")
      else:
        conditional.add(d)
      break
  if conditional.len > 0 and (branchRules.isNil or branchRules.kind != JArray):
    unknown("rules/branches/" & DefaultBranchName & " cross-validation read " &
      "unavailable — the applicability of the surviving candidate(s) cannot " &
      "be confirmed")
    return
  var matched: seq[RulesetDetailFetch] = @[]
  for d in conditional:
    if not branchRulesMentionRuleset(branchRules, d.id):
      result.lines.add("candidate " & $d.id & ": ruleset_id absent from " &
        "rules/branches/" & DefaultBranchName & " — cross-validation failed, " &
        "excluded")
    else:
      result.lines.add("candidate " & $d.id & ": all selection conditions " &
        "hold (cross-validated via rules/branches/" & DefaultBranchName & ")")
      matched.add(d)

  if matched.len == 1:
    result.status = rrsResolved
    result.rulesetId = matched[0].id
    result.detail = matched[0].body
    result.lines.add("RESOLVED ruleset " & DefaultRulesetName & " = id " &
      $matched[0].id)
  elif matched.len == 0:
    rejected("zero candidates satisfy ALL selection conditions (see per-" &
      "candidate exclusions above)")
  else:
    var ids: seq[string] = @[]
    for m in matched:
      ids.add($m.id)
    rejected("candidates " & ids.join(", ") & " ALL satisfy the selection " &
      "conditions — the admission surface is AMBIGUOUS (2+ matches)")

func policyWorkflowBindings*(policy: JsonNode): WorkflowBindings {.raises: [].} =
  ## Pure: the policy SSOT's requiredValidations identity bindings,
  ## shape-tagged (dual-shape, v1.19.1). Since the hybrid authority rotation
  ## (policy v1.19.0, 2026-11-07) workflowPath is the PRIMARY identifier —
  ## a repository-scoped numeric workflow id is not stable across repository
  ## recreation (measured: all four pre-migration ids 404 under the recreated
  ## repository), so the id survives only as `workflowIdObservation {value,
  ## observedAt}` — an observed-at record, never a binding. A policy still
  ## carrying the legacy integer `workflowId` binding (the pre-rotation
  ## shape) is adjudicated on that axis. Every entry must carry the SAME
  ## axis — mixed or absent axes are unreadable (fail-closed, the same
  ## mixed-shape rule the .github merge-admission-sanity judge applies to
  ## the policy file).
  result.kind = wbkUnreadable
  let rv = child(policy, "requiredValidations")
  if rv.isNil or rv.kind != JArray or rv.len == 0:
    return
  var sawPath = false
  var sawLegacy = false
  for entry in rv.items:
    if entry.isNil or entry.kind != JObject:
      return
    let job = child(entry, "job")
    if job.isNil or job.kind != JString or job.getStr().len == 0:
      return
    let obs = child(entry, "workflowIdObservation")
    let wid = child(entry, "workflowId")
    let obsShaped = not obs.isNil and obs.kind == JObject
    let legacyShaped = not wid.isNil and wid.kind == JInt
    if obsShaped and legacyShaped:
      return ## one entry carrying BOTH axes is ambiguous — unreadable
    if obsShaped:
      ## a present observation must be well-formed (value:int, observedAt:
      ## non-empty) — garbage is fail-closed, never read as "unobserved".
      let value = child(obs, "value")
      let stamp = child(obs, "observedAt")
      if value.isNil or value.kind != JInt:
        return
      if stamp.isNil or stamp.kind != JString or stamp.getStr().len == 0:
        return
    if legacyShaped:
      sawLegacy = true
      result.legacyInt.add((job.getStr(), wid.getInt()))
    else:
      ## obsAxis (validated above) or the null/absent pre-push placeholder —
      ## either way THIS entry's binding axis is the workflowPath.
      let path = child(entry, "workflowPath")
      if path.isNil or path.kind != JString or path.getStr().len == 0:
        return
      sawPath = true
      result.paths.add((job.getStr(), path.getStr()))
  if sawPath and not sawLegacy:
    result.kind = wbkPath
  elif sawLegacy and not sawPath:
    result.kind = wbkLegacyInt
  else:
    result.paths = @[]
    result.legacyInt = @[]

func mergeCliRequiredChecks*(source: string): seq[string] {.raises: [].} =
  ## Pure: the RequiredChecks initializer of src/cli/merge_cli.nim parsed as
  ## context names. Textual, regex-free scan (the same technique
  ## tools/ci/proof_unit_consistency_gate.nim uses on the same file) — the
  ## mirror under comparison is the COMPILED-IN constant seen as SOURCE, so
  ## the leg compares policy ↔ source, not policy ↔ binary.
  let mark = source.find("RequiredChecks*: seq[string]")
  if mark < 0:
    return
  let arr = source.find("@[", mark)
  if arr < 0:
    return
  var i = arr + 2
  while i < source.len and source[i] != ']':
    if source[i] == '"':
      let start = i + 1
      var j = start
      while j < source.len and source[j] != '"':
        inc j
      if j < source.len:
        result.add(source[start ..< j])
        i = j + 1
        continue
    inc i

func mergeCliWorkflowBindings*(source: string): WorkflowBindings {.raises: [].} =
  ## Pure: the RequiredWorkflowIds initializer of src/cli/merge_cli.nim,
  ## shape-tagged by its TUPLE DECLARATION (dual-shape, v1.19.1). The
  ## declaration names the binding axis — `workflowPath: string` (v1.19.0)
  ## or `workflowId: int` (legacy) — so the entry parse is never guessed
  ## from initializer contents: a legacy `("job", 381835906)` entry parsed
  ## as two quoted strings silently pairs ADJACENT job names (the misparse
  ## measured 2026-11-07: bsec-integrity@debt-registry-gate — a false DRIFT
  ## that self-test-failed the driver). The block keeps its historical name
  ## RequiredWorkflowIds because proof_unit_consistency_gate (f.3) pins that
  ## identifier as the standing non-emptiness invariant.
  result.kind = wbkUnreadable
  let mark = source.find("RequiredWorkflowIds*: seq[tuple")
  if mark < 0:
    return
  let declEnd = source.find("]]", mark)
  if declEnd < 0:
    return
  let decl = source[mark ..< declEnd]
  if decl.contains("workflowPath: string"):
    result.kind = wbkPath
  elif decl.contains("workflowId: int"):
    result.kind = wbkLegacyInt
  else:
    return ## an unknown declaration shape is unreadable — fail-closed
  let arr = source.find("@[", mark)
  if arr < 0 or arr < declEnd:
    return ## no initializer following the declaration — unreadable
  case result.kind
  of wbkLegacyInt:
    var i = arr + 2
    while i < source.len and source[i] != ']':
      if source[i] == '(':
        let q1 = source.find('"', i)
        if q1 < 0:
          break
        let q2 = source.find('"', q1 + 1)
        if q2 < 0:
          break
        var numStart = q2 + 1
        while numStart < source.len and source[numStart] notin {'0'..'9'}:
          inc numStart
        var numEnd = numStart
        while numEnd < source.len and source[numEnd] in {'0'..'9'}:
          inc numEnd
        if numEnd == numStart:
          break
        var wid = 0
        for k in numStart ..< numEnd:
          wid = wid * 10 + (ord(source[k]) - ord('0'))
        result.legacyInt.add((source[q1 + 1 ..< q2], wid))
        i = numEnd
        continue
      inc i
  of wbkPath:
    var i = arr + 2
    while i < source.len and source[i] != ']':
      if source[i] == '(':
        let q1 = source.find('"', i)
        if q1 < 0:
          break
        let q2 = source.find('"', q1 + 1)
        if q2 < 0:
          break
        let q3 = source.find('"', q2 + 1)
        if q3 < 0:
          break
        let q4 = source.find('"', q3 + 1)
        if q4 < 0:
          break
        result.paths.add((source[q1 + 1 ..< q2], source[q3 + 1 ..< q4]))
        i = q4 + 1
        continue
      inc i
  of wbkUnreadable:
    discard

func bindingAxisName*(kind: WorkflowBindingKind): string {.raises: [].} =
  ## Pure: the human-facing name of a binding axis for DRIFT messages.
  case kind
  of wbkPath: "workflowPath (v1.19.0)"
  of wbkLegacyInt: "workflowId (legacy integer)"
  of wbkUnreadable: "unreadable"

func renderWorkflowBindings*(b: WorkflowBindings): string {.raises: [].} =
  ## Pure: render one mirror side's bindings for DRIFT messages — the
  ## rendering itself is the evidence of WHAT was parsed, so a misparse is
  ## visible in the message (the 2026-11-07 misparse was found exactly in
  ## such a rendered line).
  var rendered: seq[string] = @[]
  case b.kind
  of wbkPath:
    for s in b.paths:
      rendered.add(s.jobName & "@" & s.workflowPath)
  of wbkLegacyInt:
    for s in b.legacyInt:
      rendered.add(s.jobName & "@" & $s.workflowId)
  of wbkUnreadable:
    return "<unreadable>"
  if rendered.len == 0:
    return "<empty>"
  rendered.join(", ")

func judgeConstantMirror*(policy: JsonNode; mergeCliSource: string;
                          expectedContexts: seq[string]): DriftResult {.raises: [].} =
  ## Pure: the POLICY <-> CONSTANTS leg of the three-way agreement
  ## (ADR-0035 §3: policy ↔ ruleset ↔ constants — three copies of one fact
  ## are not an SSOT). Two checks:
  ##   (1) the compiled-in RequiredChecks set == the policy-derived context
  ##       set (requiredValidations[].job ∪ requiredWorkflowDetection.verdictJob);
  ##   (2) the compiled-in RequiredWorkflowIds bindings == the policy's
  ##       requiredValidations bindings, on the axis BOTH sides declare
  ##       (dual-shape, v1.19.1: workflowPath since policy v1.19.0 — the
  ##       numeric id is an observed-at record, not a binding — or the
  ##       legacy integer workflowId axis; a shape mismatch between the two
  ##       sides is DRIFT, never a cross-shape misparse).
  ## A source that carries neither declaration is DRIFT (fail-closed): an
  ## unreadable mirror must never read as "in agreement".
  let srcChecks = mergeCliRequiredChecks(mergeCliSource)
  var holds = 0
  var total = 0

  inc total
  var srcCheckSet = initHashSet[string]()
  for c in srcChecks:
    srcCheckSet.incl(c)
  var expectedSet = initHashSet[string]()
  for c in expectedContexts:
    expectedSet.incl(c)
  if srcChecks.len == 0:
    result.lines.add("DRIFT constant mirror: src/cli/merge_cli.nim declares no RequiredChecks " &
      "initializer (fail-closed — an unreadable mirror is not agreement)")
  elif srcCheckSet == expectedSet:
    result.lines.add("OK    constant mirror: RequiredChecks == policy-derived " &
      contextList(expectedContexts))
    inc holds
  else:
    result.lines.add("DRIFT constant mirror: RequiredChecks " & contextList(srcChecks) &
      " != policy-derived " & contextList(expectedContexts) & " (fail-closed)")

  inc total
  let srcB = mergeCliWorkflowBindings(mergeCliSource)
  let polB = policyWorkflowBindings(policy)
  if srcB.kind == wbkUnreadable:
    result.lines.add("DRIFT constant mirror: src/cli/merge_cli.nim declares no readable " &
      "RequiredWorkflowIds binding axis (fail-closed — an unreadable mirror is not agreement)")
  elif polB.kind == wbkUnreadable:
    result.lines.add("DRIFT constant mirror: the policy's requiredValidations carry no single " &
      "binding axis (mixed or absent identity bindings — fail-closed, the same rule the " &
      ".github merge-admission-sanity judge applies)")
  elif srcB.kind != polB.kind:
    result.lines.add("DRIFT constant mirror: binding-axis mismatch — policy binds " &
      bindingAxisName(polB.kind) & " identity [" & renderWorkflowBindings(polB) &
      "], constants bind " & bindingAxisName(srcB.kind) & " [" &
      renderWorkflowBindings(srcB) & "] (fail-closed — both sides of the mirror must " &
      "carry the same axis; a mid-rotation tree is judged on ITS OWN axis, never misparsed)")
  else:
    var allPresent: bool
    if polB.kind == wbkPath:
      allPresent = srcB.paths.len == polB.paths.len
      if allPresent:
        for s in srcB.paths:
          if s notin polB.paths:
            allPresent = false
            break
    else:
      allPresent = srcB.legacyInt.len == polB.legacyInt.len
      if allPresent:
        for s in srcB.legacyInt:
          if s notin polB.legacyInt:
            allPresent = false
            break
    if allPresent:
      result.lines.add("OK    constant mirror: RequiredWorkflowIds == policy requiredValidations " &
        "(" & bindingAxisName(polB.kind) & " — " & renderWorkflowBindings(polB) & ")")
      inc holds
    else:
      result.lines.add("DRIFT constant mirror: RequiredWorkflowIds (" &
        renderWorkflowBindings(srcB) & ") != policy requiredValidations (" &
        renderWorkflowBindings(polB) & ") (fail-closed)")

  result.summary = "constant mirror: " & $holds & "/" & $total & " checks hold"
  result.lines.add(result.summary)
  result.ok = holds == total

func liveString(jn: JsonNode): string {.raises: [].} =
  ## Pure: render a live JSON value for DRIFT messages. Arrays of status
  ## check entries render as their context names — the DRIFT line for
  ## required_status_checks is the primary context-set transition signal
  ## (ADR-0035 §3), so the live set must be observable.
  if jn.isNil:
    "<missing>"
  elif jn.kind == JString:
    jn.getStr()
  elif jn.kind == JBool:
    $jn.getBool()
  elif jn.kind == JInt:
    $jn.getInt()
  elif jn.kind == JArray:
    var parts: seq[string] = @[]
    for e in jn.items:
      if e.isNil:
        parts.add("<null>")
      elif e.kind == JString:
        parts.add(e.getStr())
      elif e.kind == JObject:
        let c = child(e, "context")
        if not c.isNil and c.kind == JString:
          parts.add(c.getStr())
        else:
          parts.add("<object>")
      else:
        parts.add("<" & $e.kind & ">")
    "[" & parts.join(", ") & "]"
  else:
    "<unexpected>"

func judgeRulesetDrift*(ruleset: JsonNode; expectedContexts: seq[string];
                        sources: seq[CheckSource] = @[]):
    DriftResult {.raises: [].} =
  ## Pure: judge one ruleset JSON against EXPECTED. Deterministic judgment
  ## order: merge_queue (merge_method) -> required_status_checks (exact
  ## policy-derived context set + per-entry app-level producer control) ->
  ## pull_request (approving count) -> merge_queue (grouping_strategy). Any
  ## structural surprise is DRIFT (fail closed) — never silence.
  ## An EMPTY expected set is DRIFT (fail-closed): the expectation set is
  ## derived from the policy SSOT, and a policy that yields no context would
  ## vacuously "match" any live set.
  let rules = child(ruleset, "rules")
  if ruleset.isNil or ruleset.kind != JObject or rules.isNil or rules.kind != JArray:
    result.ok = false
    result.lines = @["DRIFT ruleset: unparsable structure (no rules array)"]
    result.summary = "ruleset drift: 0/" & $NumExpectations & " expectations hold"
    result.suggestion = SuggestionText
    return
  if expectedContexts.len == 0:
    result.ok = false
    result.lines = @["DRIFT ruleset: expected context set is EMPTY (policy SSOT " &
      "carries no required-check expectation — fail-closed)"]
    result.summary = "ruleset drift: 0/" & $NumExpectations & " expectations hold"
    result.suggestion = SuggestionText
    return

  result.ok = true
  var holds = 0
  var total = 0

  # 1. merge_queue with merge_method == "MERGE"
  inc total
  let mq = ruleOfType(ruleset, "merge_queue")
  if mq.isNil:
    result.lines.add("DRIFT merge_queue: rule missing (expected parameters.merge_method == \"MERGE\")")
  else:
    let mm = child(child(mq, "parameters"), "merge_method")
    if not mm.isNil and mm.kind == JString and mm.getStr() == "MERGE":
      result.lines.add("OK    merge_queue: parameters.merge_method == \"MERGE\"")
      inc holds
    else:
      result.lines.add("DRIFT merge_queue: parameters.merge_method == \"MERGE\" (live: " &
        liveString(mm) & ")")

  # 2. required_status_checks: exactly the policy-derived context set, and
  #    every entry carries the policy-declared app-level producer control
  #    (requiredCheckSources per context; the legacy Actions app id when the
  #    policy predates the map). Fail-closed on the ABSENCE of any expected
  #    context (the merge-eligibility verdict and the two integrity gates),
  #    on any unexpected extra context, and on an entry whose producing App
  #    differs from the expected one for THAT context.
  inc total
  let expectedText = contextList(expectedContexts)
  let rsc = ruleOfType(ruleset, "required_status_checks")
  if rsc.isNil:
    result.lines.add("DRIFT required_status_checks: rule missing (expected exactly " &
      expectedText & ")")
  else:
    let params = child(rsc, "parameters")
    var entries: seq[StatusEntry] = @[]
    if not params.isNil:
      entries = statusEntries(params)
    var missing: seq[string] = @[]
    var extras: seq[string] = @[]
    var appMismatch: seq[string] = @[]
    var seen = initHashSet[string]()
    for c in expectedContexts:
      var found = false
      let want = sourceFor(sources, c)
      for e in entries:
        if e.context == c:
          found = true
          if e.integrationId != want and c notin seen:
            seen.incl(c)
            appMismatch.add(c & " (expected=" & $want &
              ", live=" & $e.integrationId & ")")
      if not found:
        missing.add(c)
    for e in entries:
      if e.context notin expectedContexts:
        extras.add(e.context)
    if missing.len == 0 and extras.len == 0 and appMismatch.len == 0:
      result.lines.add("OK    required_status_checks: exactly " & expectedText &
        " (app-level producer control: policy-declared per-context source on every entry)")
      inc holds
    else:
      var why: seq[string] = @[]
      if missing.len > 0:
        why.add("missing context(s): " & missing.join(", "))
      if extras.len > 0:
        why.add("unexpected extra context(s): " & extras.join(", "))
      if appMismatch.len > 0:
        why.add("wrong producing App: " & appMismatch.join(", "))
      result.lines.add("DRIFT required_status_checks: expected exactly " & expectedText &
        " — " & why.join("; ") & " (live: " & liveString(child(child(rsc,
        "parameters"), "required_status_checks")) & ")")

  # 3. pull_request: approving count == 0
  inc total
  let pr = ruleOfType(ruleset, "pull_request")
  if pr.isNil:
    result.lines.add("DRIFT pull_request: rule missing (expected required_approving_review_count == 0)")
  else:
    let params = child(pr, "parameters")
    let cnt = child(params, "required_approving_review_count")
    if not cnt.isNil and cnt.kind == JInt and cnt.getInt() == 0:
      result.lines.add("OK    pull_request: required_approving_review_count == 0")
      inc holds
    else:
      result.lines.add("DRIFT pull_request: required_approving_review_count == 0 (live: " &
        liveString(cnt) & ")")

  # 4. merge_queue with grouping_strategy == "ALLGREEN" — every required
  #    check in the group must be GREEN (ADR-0032 (e) policy layer;
  #    HEADGREEN forbidden: a group > 1 would make the (B, H_PR)
  #    certification subject partial, ADR-0027 α)
  inc total
  let gq = ruleOfType(ruleset, "merge_queue")
  if gq.isNil:
    result.lines.add("DRIFT merge_queue: rule missing (expected parameters.grouping_strategy == \"ALLGREEN\")")
  else:
    let gs = child(child(gq, "parameters"), "grouping_strategy")
    if not gs.isNil and gs.kind == JString and gs.getStr() == "ALLGREEN":
      result.lines.add("OK    merge_queue: parameters.grouping_strategy == \"ALLGREEN\"")
      inc holds
    else:
      result.lines.add("DRIFT merge_queue: parameters.grouping_strategy == \"ALLGREEN\" (live: " &
        liveString(gs) & ")")

  result.summary = "ruleset drift: " & $holds & "/" & $total & " expectations hold"
  result.lines.add(result.summary)
  if holds < total:
    result.ok = false
    result.suggestion = SuggestionText

func judgeProducerObservation*(checkRuns: JsonNode; expectedContexts: seq[string];
                               sources: seq[CheckSource] = @[]):
    DriftResult {.raises: [].} =
  ## Pure: the ADDITIVE producer observation (not one of the four normative
  ## expectations). Reads the check-runs of an observed SHA and reports the
  ## producing App per expected context. GitHub publishes same-named check
  ## runs from several apps (the Actions copy and the App copy), so the
  ## predicate is EXISTENTIAL over the array: a context holds iff SOME
  ## check-run named c was produced by the expected app. A context with NO
  ## check-run produced by the expected app -> DRIFT; same-name runs from
  ## other apps are ignored (identity, not array order). A context with no
  ## check-run named c at all -> DRIFT (the context was never produced;
  ## missing != clean). `conclusion` and `head_sha` are deliberately NOT
  ## read — this leg observes producer IDENTITY, not the verdict.
  let arr = child(checkRuns, "check_runs")
  if arr.isNil or arr.kind != JArray:
    result.ok = false
    result.lines = @["DRIFT producer observation: unparsable check-runs payload (no check_runs array)"]
    result.summary = "producer observation: 0/" & $expectedContexts.len & " contexts observed"
    return
  # Completeness guard (fail-closed): a truncated read (pagination) must never
  # be read as "the context was never produced" — the two are different facts.
  let totalNode = child(checkRuns, "total_count")
  if not totalNode.isNil and totalNode.kind == JInt and totalNode.getInt() > arr.len:
    result.ok = false
    result.lines = @["DRIFT producer observation: incomplete check-runs read (total_count=" &
      $totalNode.getInt() & " > fetched=" & $arr.len &
      ") — a truncated read cannot decide the observation (fail-closed)"]
    result.summary = "producer observation: 0/" & $expectedContexts.len & " contexts observed"
    return
  var holds = 0
  for c in expectedContexts:
    var named = false          # some run carries the context name at all
    var matched = false        # some run's app.id == the expected producer
    var mismatched = false     # the first mismatching app identity is recorded
    var appId = -1
    var slug = ""
    let want = sourceFor(sources, c)
    for cr in arr.items:
      if cr.isNil or cr.kind != JObject:
        continue
      let name = child(cr, "name")
      if name.isNil or name.kind != JString or name.getStr() != c:
        continue
      named = true
      let app = child(cr, "app")
      if app.isNil or app.kind != JObject:
        continue
      let id = child(app, "id")
      if id.isNil or id.kind != JInt:
        continue
      let sl = child(app, "slug")
      var runSlug = ""
      if not sl.isNil and sl.kind == JString:
        runSlug = sl.getStr()
      if id.getInt() == want:
        appId = id.getInt()
        slug = runSlug
        matched = true
        break
      elif not mismatched:
        mismatched = true
        appId = id.getInt()
        slug = runSlug
    if not named:
      result.lines.add("DRIFT producer observation: no check-run named \"" & c &
        "\" at the observed SHA (fail-closed — missing != clean)")
    elif not matched:
      var slugText = ""
      if slug.len > 0:
        slugText = " (" & slug & ")"
      result.lines.add("DRIFT producer observation: context \"" & c &
        "\" was produced by app id " & $appId & slugText &
        " — expected app id " & $want & " for this context")
    else:
      result.lines.add("OK    producer observation: context \"" & c &
        "\" produced by app id " & $appId & " (" & slug & ")")
      inc holds
  result.summary = "producer observation: " & $holds & "/" & $expectedContexts.len &
    " contexts observed"
  result.lines.add(result.summary)
  result.ok = holds == expectedContexts.len

# ---------------------------------------------------------------------------
# Landing-mode observation — make the queue vs direct-merge boundary explicit
# ---------------------------------------------------------------------------

type
  LandingMode* = enum
    lmQueue = "queue"
    lmDirectMerge = "direct-merge"
    lmUnknown = "unknown"

func classifyLandingMode*(checkSuites: JsonNode): LandingMode {.raises: [].} =
  ## Pure: classify how an observed landed SHA reached the branch from the
  ## check-suite `head_branch` field. This is an ADDITIVE observation, never a
  ## verdict input. Only positive evidence is classified:
  ##   * any suite whose head_branch starts with QueueBranchPrefix -> lmQueue
  ##   * a suite whose head_branch equals the default branch      -> lmDirectMerge
  ## Everything else (null/absent head_branch, empty array, truncated read) is
  ## lmUnknown — the queue ref is deleted after landing, so a null head_branch
  ## is the normal post-merge state, not proof of a direct merge. Reading null
  ## as direct would fabricate the very boundary this observation exists to
  ## report honestly.
  let arr = child(checkSuites, "check_suites")
  if arr.isNil or arr.kind != JArray:
    return lmUnknown
  let totalNode = child(checkSuites, "total_count")
  if not totalNode.isNil and totalNode.kind == JInt and totalNode.getInt() > arr.len:
    return lmUnknown
  var sawDirect = false
  for cs in arr.items:
    if cs.isNil or cs.kind != JObject:
      continue
    let hb = child(cs, "head_branch")
    if hb.isNil or hb.kind != JString or hb.getStr().len == 0:
      continue
    let branch = hb.getStr()
    if branch.startsWith(QueueBranchPrefix):
      return lmQueue
    if branch == DefaultBranchName:
      sawDirect = true
  if sawDirect:
    return lmDirectMerge
  lmUnknown

func landingModeLine*(mode: LandingMode): string {.raises: [].} =
  ## Pure: the one-line rendering of a landing-mode observation.
  case mode
  of lmQueue:
    "landing mode: queue (head_branch " & QueueBranchPrefix & "...)"
  of lmDirectMerge:
    "landing mode: direct-merge boundary (head_branch " & DefaultBranchName &
      " — no merge_queue ref observed for this landing)"
  of lmUnknown:
    "landing mode: UNKNOWN (head_branch null/absent or no check-suite — " &
      "queue-vs-direct not decidable; fail-closed observation, not a verdict)"

# ---------------------------------------------------------------------------
# Direct/bypass carryability — which required contexts a push landing can carry
# ---------------------------------------------------------------------------

type
  WorkflowPushTrigger* = enum
    wptUnknown = "unknown"
      ## no recognisable top-level `on:` block — the caller keeps the context
      ## (fail-closed: an unreadable shape is never read as "cannot carry").
    wptAbsent = "absent"
      ## a recognisable `on:` block with no `push` trigger — structurally
      ## uncarryable on a direct (push-to-default-branch) landing.
    wptPresent = "present"
      ## `push` trigger present — carryable on a direct landing.

func classifyPushTrigger*(workflowText: string): WorkflowPushTrigger {.raises: [].} =
  ## Pure: does a workflow definition trigger on `push`? Used to decide which
  ## required contexts a DIRECT (bypass) landing can actually carry: only a
  ## workflow with an `on.push` trigger produces a check-run on a push-to-main
  ## landing, so a `merge_group`/`pull_request`-only workflow's context is
  ## structurally expected-absent there (ADR-0035 4(e-1)). Both the inline
  ## form (`on: push`, `on: [push, merge_group]`) and the block form (`on:`
  ## followed by an indented `push:` key) are recognised. A definition whose
  ## top-level keys are present but carry no `on:` block is `wptUnknown` — the
  ## caller treats unknown as carryable so an unrecognised shape can never
  ## silently drop an expectation.
  var inOn = false
  for raw in workflowText.splitLines():
    let stripped = raw.strip()
    if not inOn:
      if stripped.len == 0 or stripped.startsWith("#"):
        continue
      var valueStart = -1
      if raw.len >= 3 and raw[0] == 'o' and raw[1] == 'n' and raw[2] == ':':
        valueStart = 3
      elif stripped.startsWith("\"on\":"):
        valueStart = stripped.find(':') + 1
      elif stripped.startsWith("'on':"):
        valueStart = stripped.find(':') + 1
      if valueStart < 0:
        # some other top-level key before `on:` — keep scanning
        continue
      inOn = true
      var rest = ""
      if valueStart < raw.len:
        rest = raw[valueStart .. ^1].strip()
      if rest.len == 0 or rest.startsWith("#"):
        continue
      if rest == "push" or rest == "\"push\"" or rest == "'push'":
        return wptPresent
      if rest.startsWith("["):
        for item in rest.split({',', '[', ']'}):
          let tok = item.strip()
          if tok == "push" or tok == "\"push\"" or tok == "'push'":
            return wptPresent
        return wptAbsent
      if rest.startsWith("{"):
        # flow mapping — only a substring check is safe; present wins,
        # otherwise stay UNKNOWN (never fabricate "absent")
        return (if rest.contains("push"): wptPresent else: wptUnknown)
      return (if rest.contains("push"): wptPresent else: wptAbsent)
    # inside the `on:` block
    if stripped.len == 0 or stripped.startsWith("#"):
      continue
    if raw.len > 0 and raw[0] != ' ' and raw[0] != '\t':
      break                       # next top-level key ends the block
    if stripped == "push" or stripped == "push:" or stripped.startsWith("push:") or
        stripped == "- push":
      return wptPresent
  if inOn:
    return wptAbsent
  wptUnknown

func isBypassLanding*(landings: seq[BypassLanding]; sha: string): bool {.raises: [].} =
  ## Pure: true iff `sha` is the after_sha of a `bypass`-result landing.
  if sha.len == 0:
    return false
  for l in landings:
    if l.afterSha == sha:
      return true
  false

func workflowPathForContext*(policy: JsonNode; context: string): string {.raises: [].} =
  ## Pure: the declared workflowPath of one required-check context, read from
  ## requiredValidations (job -> workflowPath) or requiredWorkflowDetection
  ## (verdictJob -> workflowPath). Missing -> "" (the caller fails closed).
  let rv = child(policy, "requiredValidations")
  if not rv.isNil and rv.kind == JArray:
    for entry in rv.items:
      if entry.isNil or entry.kind != JObject:
        continue
      let job = child(entry, "job")
      if not job.isNil and job.kind == JString and job.getStr() == context:
        let wp = child(entry, "workflowPath")
        if not wp.isNil and wp.kind == JString:
          return wp.getStr()
  let rwd = child(policy, "requiredWorkflowDetection")
  if not rwd.isNil and rwd.kind == JObject:
    let vj = child(rwd, "verdictJob")
    if not vj.isNil and vj.kind == JString and vj.getStr() == context:
      let wp = child(rwd, "workflowPath")
      if not wp.isNil and wp.kind == JString:
        return wp.getStr()
  ""

# ---------------------------------------------------------------------------
# Leg 4 pure core — the read-only bypass observable
# ---------------------------------------------------------------------------

func bypassLandings*(ruleSuites: JsonNode): seq[BypassLanding] {.raises: [].} =
  ## Pure: the `bypass`-result landings of a rule-suites page run. Accepts the
  ## flattened array and the `gh api --paginate --slurp` array-of-pages shape
  ## (the same dual-shape rule the ruleset list uses). Duplicate ids are
  ## collapsed: one landing is one fact, even when a page boundary repeats it.
  ## A non-array payload yields @[] — the CALLER distinguishes that from a
  ## genuinely empty window (see judgeBypassObservation's `complete`).
  if ruleSuites.isNil or ruleSuites.kind != JArray:
    return
  var seen = initHashSet[string]()
  for page in ruleSuites.items:
    if page.isNil:
      continue
    if page.kind == JObject:
      let res = child(page, "result")
      if res.isNil or res.kind != JString or res.getStr() != "bypass":
        continue
      let after = child(page, "after_sha")
      let sha = if not after.isNil and after.kind == JString: after.getStr() else: ""
      if sha.len == 0 or sha in seen:
        continue
      seen.incl(sha)
      let pushed = child(page, "pushed_at")
      let actor = child(page, "actor_name")
      result.add(BypassLanding(
        afterSha: sha,
        pushedAt: if not pushed.isNil and pushed.kind == JString: pushed.getStr() else: "",
        actorName: if not actor.isNil and actor.kind == JString: actor.getStr() else: ""))
    elif page.kind == JArray:
      # a slurp page: recurse into it (one level, exactly the shape gh emits)
      let inner = bypassLandings(page)
      for b in inner:
        if b.afterSha notin seen:
          seen.incl(b.afterSha)
          result.add(b)

func attributeAppVerdict*(checkRuns: JsonNode; context: string;
                           appId: int = 5795152): BypassAttribution {.raises: [].} =
  ## Pure: the attribution of ONE landing from its PR-head check-runs payload.
  ## Existential over the array like judgeProducerObservation — a same-named
  ## run from another app is ignored (identity, not array order).
  ##   no run named `context` by `appId`            -> baAbsent
  ##   conclusion == "failure" / ("timed_out",
  ##     "action_required")                         -> baFailure
  ##   conclusion == "success"                      -> baSuccess
  ##   anything else ("null", "neutral", "cancelled",
  ##     "skipped", "in_progress", absent)          -> baOther
  ## A TRUNCATED read (total_count > fetched) is baAbsent with the caller
  ## recording the reason: a truncated read cannot decide presence, so it can
  ## certainly not decide success. That fail-closed direction is deliberate —
  ## the leg's only failing verdict is baSuccess, and absence never produces
  ## it.
  let arr = child(checkRuns, "check_runs")
  if arr.isNil or arr.kind != JArray:
    return baAbsent
  let totalNode = child(checkRuns, "total_count")
  if not totalNode.isNil and totalNode.kind == JInt and totalNode.getInt() > arr.len:
    return baAbsent
  for cr in arr.items:
    if cr.isNil or cr.kind != JObject:
      continue
    let name = child(cr, "name")
    if name.isNil or name.kind != JString or name.getStr() != context:
      continue
    let app = child(cr, "app")
    if app.isNil or app.kind != JObject:
      continue
    let id = child(app, "id")
    if id.isNil or id.kind != JInt or id.getInt() != appId:
      continue
    let concl = child(cr, "conclusion")
    if concl.isNil or concl.kind != JString:
      return baOther          # present but unfinished (status in_progress)
    case concl.getStr()
    of "success":
      return baSuccess
    of "failure", "timed_out", "action_required":
      return baFailure
    else:
      return baOther
  baAbsent

func attributionName*(a: BypassAttribution): string {.raises: [].} =
  ## Pure: the one-word outcome token used in every leg-4 line.
  case a
  of baFailure: "EXPECTED"
  of baSuccess: "DRIFT"
  of baAbsent: "UNATTRIBUTED"
  of baOther: "UNATTRIBUTED"

func judgeBypassObservation*(landings: seq[BypassLanding];
                             complete: bool;
                             context: string = DefaultVerdictContext;
                             appId: int = 5795152): DriftResult {.raises: [].} =
  ## Pure: leg 4's judgment over landings whose `attribution`/`note` the
  ## caller already resolved (the pure core performs no I/O — the same split
  ## judgeProducerObservation uses for its already-fetched payload).
  ##
  ## QUIET ON ORDINARY TRAFFIC: this function emits lines ONLY for bypass
  ## landings. A window with no bypass landing produces a single summary line
  ## and ok == true, so a nightly run over normal (queue-mediated) landings is
  ## silent. That property is a test, not an intention.
  ##
  ## FAIL-CLOSED ON THE OBSERVATION ITSELF: `complete == false` (a truncated
  ## or unparsable rule-suites read) is DRIFT — an unreadable window can never
  ## be read as "no bypasses happened", which is precisely the fail-open shape
  ## this leg exists to forbid ("a stale zero looks exactly like no bypasses").
  if not complete:
    result.ok = false
    result.lines = @["DRIFT bypass observation: the rule-suites read is " &
      "INCOMPLETE or unparsable — an unreadable window cannot be read as " &
      "\"no bypass landed\" (fail-closed)"]
    result.summary = "bypass observation: 0/0 landings attributable (UNKNOWN)"
    result.suggestion = SuggestionText
    return
  result.ok = true
  var expected = 0
  var drift: seq[string] = @[]
  var unattributed: seq[string] = @[]
  for l in landings:
    let shortSha = if l.afterSha.len > 12: l.afterSha[0 ..< 12] else: l.afterSha
    case l.attribution
    of baFailure:
      inc expected
      result.lines.add("OK    bypass observation: landing " & shortSha &
        " (result=bypass, " & l.pushedAt & ") is accompanied by a FAILED " &
        context & " (App " & $appId & ") — the bypass is explained: the gate said no")
    of baSuccess:
      result.lines.add("DRIFT bypass observation: landing " & shortSha &
        " (result=bypass, " & l.pushedAt & ") carries a SUCCESSFUL " & context &
        " (App " & $appId & ") — the gate passed yet the ruleset was " &
        "bypassed, which should be impossible")
      drift.add(l.afterSha)
    of baAbsent, baOther:
      let note = if l.note.len > 0: l.note else: "no verdict published"
      result.lines.add("UNATTRIBUTED bypass observation: landing " & shortSha &
        " (result=bypass, " & l.pushedAt & ") — " & note &
        " (neither EXPECTED nor DRIFT: absence of a verdict is not a verdict)")
      unattributed.add(l.afterSha)
  if landings.len == 0:
    result.lines.add("OK    bypass observation: no bypass landing in the window " &
      "(quiet — the leg fires only on bypasses)")
  result.summary = "bypass observation: " & $landings.len & " bypass landing(s) — " &
    $expected & " EXPECTED (gate refused), " & $drift.len & " DRIFT (gate passed), " &
    $unattributed.len & " UNATTRIBUTED (no verdict)"
  result.lines.add(result.summary)
  if drift.len > 0:
    result.ok = false
    result.suggestion = BypassSuggestionText

# ---------------------------------------------------------------------------
# IO boundary
# ---------------------------------------------------------------------------

# M7 no-fallback credential guard (docs/spec/diagnostic_execution_delegation.md §4):
# AXIOM_DIAG_TOKEN = explicitly provisioned diagnostic credential (in the
# delegated workflow: the in-job minted read-only installation token — a token
# that never reaches a local machine). AXIOM_DIAG_STRICT=1 refuses the `gh auth`
# fallback (operator PAT) — fail closed. The credential source is ALWAYS printed
# (never silent). Without strict mode the `gh auth` fallback stays (§2.4 native
# client); the tool does not discover credentials anywhere.
proc resolveDiagCredential(toolName: string): tuple[token, source: string] =
  let explicit = getEnv("AXIOM_DIAG_TOKEN").strip()
  if explicit.len > 0:
    result = (explicit, "AXIOM_DIAG_TOKEN")
  elif getEnv("AXIOM_DIAG_STRICT") == "1":
    stderr.writeLine(toolName & ": FAIL — AXIOM_DIAG_TOKEN absent and AXIOM_DIAG_STRICT=1: " &
      "`gh auth` credentials (operator PAT) are refused for diagnostic execution " &
      "(M7 no-fallback — docs/spec/diagnostic_execution_delegation.md §4)")
    quit(1)
  else:
    let preexisting = getEnv("GH_TOKEN").strip()
    if preexisting.len > 0:
      result = ("", "GH_TOKEN (pre-set in the environment — e.g. the job's own GITHUB_TOKEN; " &
        "NOT a diagnostic credential)")
    else:
      result = ("", "gh-auth (fallback — AXIOM_DIAG_STRICT not set; not a diagnostic credential)")
  stderr.writeLine(toolName & ": credential-source=" & result.source)

proc applyDiagCredential(toolName: string) =
  ## GH_TOKEN outranks the gh keyring natively — injecting the explicit token
  ## here makes the `gh api` fetch below use exactly it (nothing else).
  let dc = resolveDiagCredential(toolName)
  if dc.token.len > 0:
    putEnv("GH_TOKEN", dc.token)

proc fetchRuleset*(repo, id: string): tuple[ok: bool; text: string] {.axiomEffect: IoEffect.} =
  ## IO: one ruleset DETAIL fetch via the native GitHub client (used by the
  ## per-candidate detail reads of name resolution and by the --ruleset-id
  ## operator pin). Any failure (gh missing, non-zero exit, empty response)
  ## -> ok=false (fail closed).
  let (output, code) = execCmdEx("gh api repos/" & repo & "/rulesets/" & id)
  if code != 0:
    return (false, output.strip())
  if output.strip().len == 0:
    return (false, "empty response from gh api")
  (true, output)

proc fetchRulesetList*(repo: string): tuple[ok: bool; text: string] {.axiomEffect: IoEffect.} =
  ## IO: the COMPLETE paginated ruleset list (the name-resolution input).
  ## `--paginate` follows every Link-header page; `--slurp` merges the pages
  ## into ONE JSON array-of-arrays (the pure core flattens both the slurp
  ## shape and a plain flattened array). A non-zero exit anywhere in the
  ## page run -> ok=false: an incomplete page run is UNKNOWN, never an
  ## empty result (the verdict vocabulary distinguishes the two).
  let (output, code) = execCmdEx("gh api --paginate --slurp \"repos/" & repo &
    "/rulesets?includes_parents=true&per_page=100\"")
  if code != 0:
    return (false, output.strip())
  if output.strip().len == 0:
    return (false, "empty response from gh api")
  (true, output)

proc fetchBranchRules*(repo, branch: string): tuple[ok: bool; text: string] {.axiomEffect: IoEffect.} =
  ## IO: the rules/branches/<branch> merged rule list — the
  ## cross-validation read that proves the resolved ruleset applies to
  ## refs/heads/<branch>. Any failure -> ok=false (the cross-validation
  ## then reports UNKNOWN, never a silent pass).
  let (output, code) = execCmdEx("gh api repos/" & repo & "/rules/branches/" & branch)
  if code != 0:
    return (false, output.strip())
  if output.strip().len == 0:
    return (false, "empty response from gh api")
  (true, output)

func mergePaginatedCheckPayload(payload: JsonNode; listKey: string): JsonNode {.raises: [].} =
  ## Pure: fold a paginated check-runs / check-suites read into ONE payload of
  ## the single-page shape the pure judgment consumes. Accepts the single-page
  ## object shape (`{"total_count": N, "<listKey>": [...]}`) and the
  ## `gh api --paginate --slurp` array-of-page-objects shape. Entries of every
  ## page are concatenated in page order and total_count is the largest page
  ## total_count (every page reports the same repository total). Any other
  ## shape -> nil so the caller fails closed (unparsable payload).
  if payload.isNil:
    return nil
  if payload.kind == JObject:
    let arr = child(payload, listKey)
    if arr.isNil or arr.kind != JArray:
      return nil
    return payload
  if payload.kind != JArray:
    return nil
  var items = newJArray()
  var total = -1
  var pages = 0
  for page in payload.items:
    if page.isNil or page.kind != JObject:
      return nil
    let arr = child(page, listKey)
    if arr.isNil or arr.kind != JArray:
      return nil
    inc pages
    let t = child(page, "total_count")
    if not t.isNil and t.kind == JInt and t.getInt() > total:
      total = t.getInt()
    for it in arr.items:
      items.add(it)
  if pages == 0:
    return nil
  result = newJObject()
  result["total_count"] = %(if total >= 0: total else: items.len)
  result[listKey] = items

func mergePaginatedCheckRuns*(payload: JsonNode): JsonNode {.raises: [].} =
  ## Pure: merged check-runs payload (issue #1589). A landing can carry more
  ## than one page of check-runs (measured 2026-12-25: the observed SHA
  ## 5d657990b5 had total_count=415 across five pages), so a single
  ## per_page=100 page is NOT the complete check-run set.
  mergePaginatedCheckPayload(payload, "check_runs")

func mergePaginatedCheckSuites*(payload: JsonNode): JsonNode {.raises: [].} =
  ## Pure: merged check-suites payload (issue #1589). The same SHA carried 151
  ## check-suites across two pages; a truncated suite read is UNKNOWN landing
  ## mode, so the landing-mode observation needs every page too.
  mergePaginatedCheckPayload(payload, "check_suites")

proc fetchCheckRuns*(repo, sha: string): tuple[ok: bool; text: string] {.axiomEffect: IoEffect.} =
  ## IO: live check-runs read for the additive producer observation. Any
  ## failure -> ok=false (fail closed) — the observation is never skipped
  ## silently once a SHA was requested.
  ## per_page=100 is REQUIRED (measured 2026-10-21): the default page size
  ## (30) truncates a landing's check-run set (31+ entries) and a truncated
  ## read would be misreported as a MISSING context — a false drift signal.
  ## The judgment also compares total_count against the fetched count, so a
  ## truncation can never be read as "the context was never produced".
  ## PAGINATED (issue #1589, measured 2026-12-25, run 51779775323): a landing
  ## can carry MORE than one page (the observed SHA 5d657990b5 had
  ## total_count=415 across five pages), so the single per_page=100 read
  ## truncated and the completeness guard reported a FALSE drift. `--paginate`
  ## follows every Link-header page (Q19 rule), `--slurp` returns the pages as
  ## one JSON array, and the pure merge folds them into the single payload
  ## object shape the judgment consumes.
  let (output, code) = execCmdEx(
    "gh api --paginate --slurp \"repos/" & repo & "/commits/" & sha &
    "/check-runs?per_page=100\"")
  if code != 0:
    return (false, output.strip())
  if output.strip().len == 0:
    return (false, "empty response from gh api")
  var parsed: JsonNode = nil
  try:
    parsed = parseJson(output)
  except JsonParsingError:
    return (false, "unparsable check-runs JSON from gh api")
  let merged = mergePaginatedCheckRuns(parsed)
  if merged.isNil:
    return (false, "unparsable check-runs payload shape from gh api")
  (true, $merged)

proc fetchCheckSuites*(repo, sha: string): tuple[ok: bool; text: string] {.axiomEffect: IoEffect.} =
  ## IO: live check-suites read for the additive landing-mode observation.
  ## per_page=100 mirrors fetchCheckRuns (the default 30 truncates); PAGINATED
  ## like fetchCheckRuns (issue #1589: 151 check-suites across two pages at the
  ## observed SHA). Any failure -> ok=false at the observation layer; the caller
  ## reports UNKNOWN and does NOT fail the run — a null/absent head_branch
  ## is the normal post-landing state, so an unreachable suite surface is
  ## unobserved, not drift.
  let (output, code) = execCmdEx(
    "gh api --paginate --slurp \"repos/" & repo & "/commits/" & sha &
    "/check-suites?per_page=100\"")
  if code != 0:
    return (false, output.strip())
  if output.strip().len == 0:
    return (false, "empty response from gh api")
  var parsed: JsonNode = nil
  try:
    parsed = parseJson(output)
  except JsonParsingError:
    return (false, "unparsable check-suites JSON from gh api")
  let merged = mergePaginatedCheckSuites(parsed)
  if merged.isNil:
    return (false, "unparsable check-suites payload shape from gh api")
  (true, $merged)

proc fetchRuleSuites*(repo, branch, timePeriod: string):
    tuple[ok: bool; text: string] {.axiomEffect: IoEffect.} =
  ## IO: the rule-suites history of one ref (leg 4's landing feed). Needs only
  ## `administration: read` (measured 2026-11-25: the job token reads it).
  ## `--paginate --slurp` yields the array-of-pages shape bypassLandings
  ## flattens. Any non-zero exit in the page run -> ok=false: an incomplete
  ## page run is UNKNOWN, never an empty window.
  let (output, code) = execCmdEx("gh api --paginate --slurp \"repos/" & repo &
    "/rulesets/rule-suites?ref=" & branch & "&time_period=" & timePeriod &
    "&per_page=100\"")
  if code != 0:
    return (false, output.strip())
  if output.strip().len == 0:
    return (false, "empty response from gh api")
  (true, output)

proc fetchAssociatedPulls*(repo, sha: string):
    tuple[ok: bool; text: string] {.axiomEffect: IoEffect.} =
  ## IO: the commits/<sha>/pulls attribution read — which PR produced this
  ## landing, and what its HEAD sha was. The App-5795152 `admission-check` is
  ## published on that head, NOT on the merge commit (measured 2026-11-25:
  ## 26/26 bypass landings have an ABSENT App check at the merge commit).
  ## `contents: read` suffices. Any failure -> ok=false (fail closed: an
  ## unreachable attribution surface is UNATTRIBUTED, never "no bypass").
  let (output, code) = execCmdEx(
    "gh api repos/" & repo & "/commits/" & sha & "/pulls")
  if code != 0:
    return (false, output.strip())
  if output.strip().len == 0:
    return (false, "empty response from gh api")
  (true, output)

func firstPullHead*(pulls: JsonNode): tuple[ok: bool; sha: string] {.raises: [].} =
  ## Pure: the head sha of the first associated PR. `ok == false` means no
  ## associated PR was found (a direct push) — a distinct fact from a read
  ## failure, which the caller records separately.
  if pulls.isNil or pulls.kind != JArray:
    return (false, "")
  for p in pulls.items:
    if p.isNil or p.kind != JObject:
      continue
    let head = child(p, "head")
    if head.isNil or head.kind != JObject:
      continue
    let sha = child(head, "sha")
    if not sha.isNil and sha.kind == JString and sha.getStr().len > 0:
      return (true, sha.getStr())
  (false, "")

proc carryableOnDirectLanding*(policy: JsonNode; sources: seq[CheckSource]):
    seq[CheckSource] {.axiomEffect: IoEffect.} =
  ## IO: the required contexts a direct (push-to-default-branch) landing can
  ## actually carry — those whose WORKFLOW DEFINITION triggers on `push`,
  ## derived from the workflow files named by the policy SSOT (never
  ## hardcoded). A context is DROPPED only when its workflow file is readable
  ## and its top-level `on:` block is recognisably absent of `push`; an
  ## unreadable file, a missing workflowPath, or an unrecognised shape keeps
  ## the context (fail-closed: this observation must never silently discard an
  ## expectation).
  result = @[]
  for s in sources:
    let path = workflowPathForContext(policy, s.context)
    if path.len == 0:
      result.add(s)
      continue
    var text = ""
    var readable = true
    try:
      text = readFile(path)
    except CatchableError:
      readable = false
    if readable and classifyPushTrigger(text) == wptAbsent:
      continue                       # structurally expected-absent on a direct landing
    result.add(s)

proc loadPolicy(path: string): tuple[ok: bool; text: string] {.axiomEffect: IoEffect.} =
  ## IO: the policy SSOT read (CWD-relative default). Unreadable -> fail
  ## closed: the expectation set cannot be derived, so no judgment is
  ## possible (silently judging against an empty set would be theatre).
  if not fileExists(path):
    return (false, "policy SSOT not found: " & path)
  try:
    (true, readFile(path))
  except CatchableError:
    (false, "unreadable policy SSOT: " & path)

proc main() {.axiomEffect: IoEffect.} =
  var rulesetFile = ""
  var policyFile = DefaultPolicyPath
  var mergeCliSource = DefaultMergeCliSource
  var repo = DefaultRulesetRepo
  var id = ""
  var observeSha = ""
  var observeBypasses = false
  var timePeriod = DefaultTimePeriod
  var allowUnavailableRuleset = false
  let args = commandLineParams()
  var i = 0
  while i < args.len:
    if args[i] == "--ruleset-file" and i + 1 < args.len:
      rulesetFile = args[i + 1]
      inc i
    elif args[i] == "--policy-file" and i + 1 < args.len:
      policyFile = args[i + 1]
      inc i
    elif args[i] == "--merge-cli-source" and i + 1 < args.len:
      mergeCliSource = args[i + 1]
      inc i
    elif args[i] == "--repo" and i + 1 < args.len:
      repo = args[i + 1]
      inc i
    elif args[i] == "--ruleset-id" and i + 1 < args.len:
      id = args[i + 1]
      inc i
    elif args[i] == "--observe-sha" and i + 1 < args.len:
      observeSha = args[i + 1]
      inc i
    elif args[i] == "--observe-bypasses":
      observeBypasses = true
    elif args[i] == "--time-period" and i + 1 < args.len:
      timePeriod = args[i + 1]
      inc i
    elif args[i] == "--allow-unavailable-ruleset":
      allowUnavailableRuleset = true
    else:
      stderr.writeLine("merge_ruleset_drift_monitor: unknown argument: " & args[i])
      stderr.writeLine("usage: merge_ruleset_drift_monitor [--ruleset-file <path>] " &
        "[--policy-file <path>] [--merge-cli-source <path>] [--repo <owner/repo>] " &
        "[--ruleset-id <id>] [--observe-sha <sha>] [--observe-bypasses] " &
        "[--time-period day|week|month] [--allow-unavailable-ruleset]")
      quit(1)
    inc i

  # ── expectation set: derived from the policy SSOT (never hardcoded here) ──
  let policyLoaded = loadPolicy(policyFile)
  if not policyLoaded.ok:
    stderr.writeLine("merge_ruleset_drift_monitor: FAIL — policy SSOT load failed " &
      "(fail closed): " & policyLoaded.text)
    quit(1)
  var policy: JsonNode = nil
  try:
    policy = parseJson(policyLoaded.text)
  except JsonParsingError:
    stderr.writeLine("merge_ruleset_drift_monitor: FAIL — unparsable policy SSOT JSON (fail closed): " &
      policyFile)
    quit(1)
  let expected = expectedStatusContexts(policy)
  if expected.len == 0:
    stderr.writeLine("merge_ruleset_drift_monitor: FAIL — policy SSOT yields NO expected " &
      "required-check context (fail closed): " & policyFile)
    quit(1)
  let sources = expectedCheckSources(policy, expected)

  echo "merge_ruleset_drift_monitor: policy SSOT " & policyFile &
    " — expected required-check contexts: " & contextList(expected)
  for s in sources:
    echo "  expected source: " & s.context & " <- app id " & $s.appId

  # ── leg 1: policy <-> constants (static; no credential, always performed) ──
  var mergeCliText = ""
  try:
    mergeCliText = readFile(mergeCliSource)
  except CatchableError:
    stderr.writeLine("merge_ruleset_drift_monitor: FAIL — cannot read the constant mirror " &
      "source (fail closed): " & mergeCliSource)
    quit(1)
  let mirror = judgeConstantMirror(policy, mergeCliText, expected)
  for line in mirror.lines:
    echo "  " & line
  var ok = mirror.ok

  # ── credential: resolved ONCE, before any live fetch ──
  if rulesetFile.len == 0 or observeSha.len > 0 or observeBypasses:
    applyDiagCredential("merge_ruleset_drift_monitor")

  # ── leg 2: policy <-> live ruleset (needs Administration:read) ──
  var ruleset: JsonNode = nil
  var rulesetPerformed = false
  var rulesetSource = ""
  if rulesetFile.len > 0:
    try:
      ruleset = parseJson(readFile(rulesetFile))
    except JsonParsingError:
      stderr.writeLine("merge_ruleset_drift_monitor: FAIL — unparsable ruleset JSON (fail closed)")
      quit(1)
    except CatchableError:
      stderr.writeLine("merge_ruleset_drift_monitor: FAIL — cannot read ruleset file: " & rulesetFile)
      quit(1)
    rulesetPerformed = true
    rulesetSource = "file " & rulesetFile
  elif id.len > 0:
    # operator pin: fetch this exact id (reproduction / pinned runs) — the
    # name resolution is skipped by explicit request, never silently.
    let fetched = fetchRuleset(repo, id)
    if fetched.ok:
      try:
        ruleset = parseJson(fetched.text)
      except JsonParsingError:
        stderr.writeLine("merge_ruleset_drift_monitor: FAIL — unparsable ruleset JSON (fail closed)")
        quit(1)
      rulesetPerformed = true
      rulesetSource = "live " & repo & " ruleset " & id
    elif allowUnavailableRuleset:
      echo "  ruleset judgment: NOT PERFORMED (live ruleset fetch failed: " &
        firstLine(fetched.text) & ") — DEGRADED MODE (--allow-unavailable-ruleset): " &
        "the remaining legs decide the verdict; the ruleset <-> policy leg is UNJUDGED"
    else:
      stderr.writeLine("merge_ruleset_drift_monitor: FAIL — ruleset fetch failed (fail closed): " &
        fetched.text)
      quit(1)
  else:
    # name resolution (hybrid authority rotation, policy v1.19.0) — the
    # RULESET IDENTITY semantics at the top of this file.
    let list = fetchRulesetList(repo)
    if not list.ok and allowUnavailableRuleset:
      echo "  ruleset judgment: NOT PERFORMED (live ruleset list fetch failed: " &
        firstLine(list.text) & ") — DEGRADED MODE (--allow-unavailable-ruleset): " &
        "the remaining legs decide the verdict; the ruleset <-> policy leg is UNJUDGED"
    elif not list.ok:
      stderr.writeLine("merge_ruleset_drift_monitor: FAIL — ruleset list fetch failed " &
        "(fail closed): " & list.text)
      quit(1)
    else:
      var pages: JsonNode = nil
      try:
        pages = parseJson(list.text)
      except JsonParsingError:
        stderr.writeLine("merge_ruleset_drift_monitor: FAIL — unparsable ruleset list " &
          "JSON (fail closed)")
        quit(1)
      let candIds = listLevelCandidateIds(pages, repo)
      var details: seq[RulesetDetailFetch] = @[]
      for cid in candIds:
        let fetched = fetchRuleset(repo, $cid)
        if fetched.ok:
          var body: JsonNode = nil
          var parsedOk = true
          try:
            body = parseJson(fetched.text)
          except JsonParsingError:
            parsedOk = false
          details.add(RulesetDetailFetch(id: cid, ok: parsedOk, body: body))
        else:
          details.add(RulesetDetailFetch(id: cid, ok: false, body: nil))
      let branchFetched = fetchBranchRules(repo, DefaultBranchName)
      var branchRules: JsonNode = nil
      if branchFetched.ok:
        try:
          branchRules = parseJson(branchFetched.text)
        except JsonParsingError:
          branchRules = nil
      let resolution = resolveMainRuleset(pages, true, details, branchRules,
        expected, repo, sources)
      for line in resolution.lines:
        echo "  " & line
      case resolution.status
      of rrsResolved:
        ruleset = resolution.detail
        rulesetPerformed = true
        rulesetSource = "live " & repo & " ruleset " & $resolution.rulesetId &
          " (resolved by name \"" & DefaultRulesetName & "\")"
      of rrsUnknown:
        if allowUnavailableRuleset:
          echo "  ruleset judgment: NOT PERFORMED (ruleset resolution UNKNOWN — " &
            "see the lines above) — DEGRADED MODE (--allow-unavailable-ruleset): " &
            "the remaining legs decide the verdict; the ruleset <-> policy leg is UNJUDGED"
        else:
          stderr.writeLine("merge_ruleset_drift_monitor: FAIL — ruleset resolution " &
            "UNKNOWN (fail closed — UNKNOWN is a missing observation, never a judgment)")
          quit(1)
      of rrsRejected:
        # a JUDGMENT (not an observation failure): the live admission surface
        # is absent or ambiguous — the standing drift signal, fail-closed.
        ok = false
        echo "  " & SuggestionText

  if rulesetPerformed:
    let verdict = judgeRulesetDrift(ruleset, expected, sources)
    echo "merge_ruleset_drift_monitor: " & rulesetSource
    for line in verdict.lines:
      echo "  " & line
    if not verdict.ok:
      echo "  " & verdict.suggestion
      ok = false

  # ── leg 3: policy <-> live producer (check-runs app id; checks:read) ──
  if observeSha.len > 0:
    # Landing-kind awareness (ADR-0035 4(e-1)): a DIRECT (bypass) landing
    # cannot carry merge_group-only contexts, so judge only the push-carryable
    # producer set. Positive bypass evidence comes from the rule-suites read;
    # an unreadable/unparsable window keeps the strict full-set judgment
    # (fail-closed — "unknown landing kind" is never read as "bypass").
    var bypassLanding = false
    let ruleSuitesFeed = fetchRuleSuites(repo, "refs/heads/" & DefaultBranchName, timePeriod)
    if ruleSuitesFeed.ok:
      var rsJson: JsonNode = nil
      try:
        rsJson = parseJson(ruleSuitesFeed.text)
      except JsonParsingError:
        rsJson = nil
      if not rsJson.isNil:
        bypassLanding = isBypassLanding(bypassLandings(rsJson), observeSha)

    var judgeExpected = expected
    var judgeSources = sources
    var judged = true
    if bypassLanding:
      let carryable = carryableOnDirectLanding(policy, sources)
      if carryable.len == 0:
        echo "  DRIFT producer observation: direct/bypass landing at " & observeSha &
          " but NO required context is carryable on a push landing — cannot judge (fail closed)"
        ok = false
        judged = false
      else:
        judgeSources = carryable
        judgeExpected = @[]
        var carryableSet = initHashSet[string]()
        for s in carryable:
          carryableSet.incl(s.context)
          judgeExpected.add(s.context)
        for s in sources:
          if s.context notin carryableSet:
            echo "  producer observation: \"" & s.context &
              "\" not carried by a direct/bypass landing (workflow has no on.push) — " &
              "structurally expected-absent; the bypass is attributed by leg 4"

    let runs = fetchCheckRuns(repo, observeSha)
    if not runs.ok:
      echo "  DRIFT producer observation: check-runs fetch failed (fail closed): " &
        firstLine(runs.text)
      ok = false
    else:
      var checkRuns: JsonNode = nil
      try:
        checkRuns = parseJson(runs.text)
      except JsonParsingError:
        echo "  DRIFT producer observation: unparsable check-runs JSON (fail closed)"
        ok = false
      if judged and not checkRuns.isNil:
        let obs = judgeProducerObservation(checkRuns, judgeExpected, judgeSources)
        for line in obs.lines:
          echo "  " & line
        if not obs.ok:
          ok = false
    # Additive landing-mode observation (NOT a verdict input): make the queue
    # vs direct-merge boundary explicit. Queue refs are deleted after landing,
    # so head_branch is commonly null — report UNKNOWN explicitly rather than
    # guess. Never flips `ok` (unobserved != drift).
    let suites = fetchCheckSuites(repo, observeSha)
    if not suites.ok:
      echo "  landing mode: UNKNOWN (check-suites fetch failed: " &
        firstLine(suites.text) & ")"
    else:
      var suitesJson: JsonNode = nil
      var suitesParsed = true
      try:
        suitesJson = parseJson(suites.text)
      except JsonParsingError:
        suitesParsed = false
      if not suitesParsed:
        echo "  landing mode: UNKNOWN (unparsable check-suites JSON)"
      else:
        echo "  " & landingModeLine(classifyLandingMode(suitesJson))
  else:
    echo "  producer observation: NOT PERFORMED (no --observe-sha) — additive observation, " &
      "not one of the four normative expectations"

  # ── leg 4: the read-only bypass observable (rule-suites + PR-head App check) ──
  if observeBypasses:
    let verdictContext = block:
      var c = DefaultVerdictContext
      let rwd = child(policy, "requiredWorkflowDetection")
      if not rwd.isNil and rwd.kind == JObject:
        let vj = child(rwd, "verdictJob")
        if not vj.isNil and vj.kind == JString and vj.getStr().len > 0:
          c = vj.getStr()
      c
    let verdictApp = expectedCheckSourceId(policy, verdictContext)
    let suites = fetchRuleSuites(repo, "refs/heads/" & DefaultBranchName, timePeriod)
    if not suites.ok:
      # fail closed: an unreadable window is UNKNOWN, never "no bypasses"
      echo "  DRIFT bypass observation: rule-suites fetch failed (fail closed): " &
        firstLine(suites.text)
      ok = false
    else:
      var suitesJson: JsonNode = nil
      var parsed = true
      try:
        suitesJson = parseJson(suites.text)
      except JsonParsingError:
        parsed = false
      if not parsed:
        echo "  DRIFT bypass observation: unparsable rule-suites JSON (fail closed)"
        ok = false
      else:
        # Resolve each bypass landing's attribution at the PR head (the surface
        # the App check actually appears on), then judge the resolved set.
        var landings = bypassLandings(suitesJson)
        for i in 0 ..< landings.len:
          let afterSha = landings[i].afterSha
          let pulls = fetchAssociatedPulls(repo, afterSha)
          if not pulls.ok:
            landings[i].attribution = baAbsent
            landings[i].note = "the associated-PR read failed (" &
              firstLine(pulls.text) & ") — the attribution surface is unreachable"
            continue
          var pullsJson: JsonNode = nil
          var pullsParsed = true
          try:
            pullsJson = parseJson(pulls.text)
          except JsonParsingError:
            pullsParsed = false
          if not pullsParsed:
            landings[i].attribution = baAbsent
            landings[i].note = "the associated-PR payload is unparsable"
            continue
          let head = firstPullHead(pullsJson)
          if not head.ok:
            landings[i].attribution = baAbsent
            landings[i].note = "no associated pull request (direct push) — the App " &
              "check has no PR head to be published on"
            continue
          let runs = fetchCheckRuns(repo, head.sha)
          if not runs.ok:
            landings[i].attribution = baAbsent
            landings[i].note = "the PR-head check-runs read failed (" &
              firstLine(runs.text) & ")"
            continue
          var runsJson: JsonNode = nil
          var runsParsed = true
          try:
            runsJson = parseJson(runs.text)
          except JsonParsingError:
            runsParsed = false
          if not runsParsed:
            landings[i].attribution = baAbsent
            landings[i].note = "the PR-head check-runs payload is unparsable"
            continue
          let a = attributeAppVerdict(runsJson, verdictContext, verdictApp)
          landings[i].attribution = a
          let shortHead = if head.sha.len > 12: head.sha[0 ..< 12] else: head.sha
          case a
          of baAbsent:
            landings[i].note = "no " & verdictContext & " check-run from App " &
              $verdictApp & " on the PR head " & shortHead
          of baOther:
            landings[i].note = "the " & verdictContext & " check-run from App " &
              $verdictApp & " on the PR head " & shortHead &
              " carries no terminal verdict (in_progress/neutral/cancelled)"
          else:
            landings[i].note = ""
        let verdict = judgeBypassObservation(landings, true, verdictContext, verdictApp)
        echo "  bypass observation (" & repo & " " & timePeriod & ", context " &
          verdictContext & " <- App " & $verdictApp & " at the PR head)"
        for line in verdict.lines:
          echo "  " & line
        if not verdict.ok:
          echo "  " & verdict.suggestion
          ok = false
  else:
    echo "  bypass observation: NOT PERFORMED (no --observe-bypasses) — additive " &
      "read-only observation, not one of the four normative expectations"

  quit(if ok: 0 else: 1)

when isMainModule:
  main()
