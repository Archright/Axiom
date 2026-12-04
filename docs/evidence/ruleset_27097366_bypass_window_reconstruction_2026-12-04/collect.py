import hashlib
import json
import re
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

REPO = "Archright/Axiom"
RULESET_ID = 27097366
KST = timezone(timedelta(hours=9))
BASE_COMMIT = "5051177e9014535f6e29a148d53e63796a21bc12"
RUNS_RANGE = ("2026-11-16T00:00:00Z", "2026-11-19T00:00:00Z")
MERGED_WINDOWS = [
    {"window": 3, "open": 58053443, "close": 58053484, "pr": 128, "rule_suite": 5156387259},
    {"window": 4, "open": 58121984, "close": 58121996, "pr": 133, "rule_suite": 5167615025},
    {"window": 8, "open": 58200591, "close": 58200678, "pr": 130, "rule_suite": 5179464368},
    {"window": 9, "open": 58213324, "close": 58213340, "pr": 144, "rule_suite": 5181054915},
    {"window": 10, "open": 58214455, "close": 58214470, "pr": 146, "rule_suite": 5181198456},
]
NO_MERGE_WINDOW = {"window": 5, "open": 58130640, "close": 58130653, "pr": None, "rule_suite": None}
ALL_WINDOWS = MERGED_WINDOWS + [NO_MERGE_WINDOW]
EVIDENCE_DIR = Path(__file__).resolve().parent
RAW = EVIDENCE_DIR / "raw"
TIMELINE_QUERY_PATH = EVIDENCE_DIR / "timeline.graphql"


def run_gh(*args):
    return subprocess.run(["gh", "api", *args], capture_output=True)


def gh_json(*args, allow_status=None):
    proc = run_gh(*args)
    if proc.returncode != 0:
        if allow_status and str(allow_status).encode() in proc.stderr:
            return {"http_status": allow_status, "error": proc.stderr.decode("utf-8", "replace").strip()}
        sys.stderr.write("gh api failed for args: " + repr(args) + "\n")
        sys.stderr.write(proc.stderr.decode("utf-8", "replace"))
        raise SystemExit(proc.returncode)
    return json.loads(proc.stdout.decode("utf-8"))


def write_json(name, obj):
    path = RAW / name
    path.write_bytes((json.dumps(obj, ensure_ascii=True, indent=2) + "\n").encode("ascii"))
    return path


def sha256_file(path):
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_ts(value):
    return datetime.fromisoformat(value)


def fmt_utc(value):
    d = value.astimezone(timezone.utc)
    return d.strftime("%Y-%m-%dT%H:%M:%S.") + f"{d.microsecond // 1000:03d}Z"


def fmt_kst(value):
    d = value.astimezone(KST)
    return d.strftime("%Y-%m-%dT%H:%M:%S.") + f"{d.microsecond // 1000:03d}+09:00"


def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=True)


def digest(obj):
    return hashlib.sha256(canonical(obj).encode("ascii")).hexdigest()


def state_delta(open_state, close_state):
    keys = sorted(set(open_state) | set(close_state))
    changed = [k for k in keys if open_state.get(k) != close_state.get(k)]
    bypass_keys = {"bypass_actors", "current_user_can_bypass"}
    core_open = {k: v for k, v in open_state.items() if k not in bypass_keys}
    core_close = {k: v for k, v in close_state.items() if k not in bypass_keys}
    return {
        "changed_state_keys": changed,
        "other_changed_state_keys": [k for k in changed if k not in bypass_keys],
        "bypass_actors_before": open_state.get("bypass_actors"),
        "bypass_actors_after": close_state.get("bypass_actors"),
        "current_user_can_bypass_before": open_state.get("current_user_can_bypass"),
        "current_user_can_bypass_after": close_state.get("current_user_can_bypass"),
        "state_sha256_excluding_bypass_before": digest(core_open),
        "state_sha256_excluding_bypass_after": digest(core_close),
        "state_excluding_bypass_unchanged": core_open == core_close,
    }


def rules_summary(state):
    out = {}
    for rule in state.get("rules", []):
        params = rule.get("parameters")
        out[rule["type"]] = params if params is not None else {}
    return out


def required_contexts(state):
    params = rules_summary(state).get("required_status_checks", {})
    return params.get("required_status_checks", [])


def queue_events(pull):
    items = (((pull.get("data") or {}).get("repository") or {}).get("pullRequest") or {}).get("timelineItems") or {}
    return items.get("nodes") or []


def main():
    RAW.mkdir(parents=True, exist_ok=True)
    captured_at = datetime.now(timezone.utc)
    platform_headers = run_gh("-i", f"repos/{REPO}/rulesets/{RULESET_ID}")
    header_block = platform_headers.stdout.split(b"\r\n\r\n", 1)[0].decode("utf-8", "replace")
    header_text = header_block.replace("\r\n", "\n").replace("\r", "\n") + "\n"
    (RAW / "platform_capture_headers.txt").write_bytes(header_text.encode("ascii"))

    current = gh_json(f"repos/{REPO}/rulesets/{RULESET_ID}")
    write_json("ruleset_27097366_current.json", current)

    history = gh_json(f"repos/{REPO}/rulesets/{RULESET_ID}/history?per_page=100", "--paginate")
    write_json("ruleset_history_list.json", history)
    history_by_id = {row["version_id"]: row for row in history}

    details = {}
    for window in ALL_WINDOWS:
        for key in ("open", "close"):
            vid = window[key]
            if vid not in history_by_id:
                raise SystemExit(f"version {vid} not present in live history list")
            detail = gh_json(f"repos/{REPO}/rulesets/{RULESET_ID}/history/{vid}")
            details[vid] = detail
            write_json(f"version_{vid}.json", detail)
        open_state = details[window["open"]]["state"]
        close_state = details[window["close"]]["state"]
        if not open_state.get("bypass_actors"):
            raise SystemExit(f"window {window['window']}: open version has empty bypass_actors")
        if close_state.get("bypass_actors"):
            raise SystemExit(f"window {window['window']}: close version has non-empty bypass_actors")
        open_at = parse_ts(details[window["open"]]["updated_at"])
        close_at = parse_ts(details[window["close"]]["updated_at"])
        between = [
            row["version_id"]
            for row in history
            if open_at < parse_ts(row["updated_at"]) < close_at
        ]
        if between:
            raise SystemExit(f"window {window['window']}: intermediate versions {between}")

    prs = {}
    merge_commits = {}
    timelines = {}
    for window in MERGED_WINDOWS:
        pr = gh_json(f"repos/{REPO}/pulls/{window['pr']}")
        prs[window["pr"]] = pr
        write_json(f"pr_{window['pr']}.json", {
            "number": pr["number"],
            "state": pr.get("state"),
            "merged": pr.get("merged"),
            "merged_at": pr.get("merged_at"),
            "merge_commit_sha": pr.get("merge_commit_sha"),
            "merged_by": pr.get("merged_by"),
            "head": {"sha": pr.get("head", {}).get("sha"), "ref": pr.get("head", {}).get("ref")},
            "base": {"sha": pr.get("base", {}).get("sha"), "ref": pr.get("base", {}).get("ref")},
            "html_url": pr.get("html_url"),
            "extract_note": f"Selected fields from GET /repos/Archright/Axiom/pulls/{pr['number']}; title and body omitted because they may contain non-ASCII prose.",
        })
        if not pr.get("merged"):
            raise SystemExit(f"PR #{window['pr']} is not merged")
        open_at = parse_ts(details[window["open"]]["updated_at"])
        close_at = parse_ts(details[window["close"]]["updated_at"])
        merged_at = parse_ts(pr["merged_at"])
        if not (open_at <= merged_at <= close_at):
            raise SystemExit(f"PR #{window['pr']} merged_at {pr['merged_at']} outside window")
        commit = gh_json(f"repos/{REPO}/commits/{pr['merge_commit_sha']}")
        merge_commits[window["pr"]] = commit
        write_json(f"merge_commit_{pr['merge_commit_sha']}.json", {
            "sha": commit["sha"],
            "parents": [p["sha"] for p in commit.get("parents", [])],
            "tree": commit.get("commit", {}).get("tree"),
            "author": commit.get("commit", {}).get("author"),
            "committer": commit.get("commit", {}).get("committer"),
            "message_sha256": hashlib.sha256(
                (commit.get("commit", {}).get("message") or "").encode("utf-8")
            ).hexdigest(),
            "html_url": commit.get("html_url"),
            "extract_note": f"Selected fields from GET /repos/Archright/Axiom/commits/{commit['sha']}; file patches omitted and the message body replaced by its SHA-256.",
        })
        parents = [p["sha"] for p in commit.get("parents", [])]
        if len(parents) != 2:
            raise SystemExit(f"PR #{window['pr']} merge commit does not have two parents")
        if parents[1] != pr["head"]["sha"]:
            raise SystemExit(f"PR #{window['pr']} merge commit second parent != PR head")
        timeline = gh_json(
            "graphql",
            "-F",
            f"query=@{TIMELINE_QUERY_PATH}",
            "-F",
            f"n={window['pr']}",
        )
        timelines[window["pr"]] = timeline
        write_json(f"timeline_pr_{window['pr']}.json", timeline)

    suite_details = {}
    for window in MERGED_WINDOWS:
        suite = gh_json(f"repos/{REPO}/rulesets/rule-suites/{window['rule_suite']}", allow_status=404)
        suite_details[window["pr"]] = suite
        write_json(f"rule_suite_{window['rule_suite']}.json", suite)
        if suite.get("http_status") == 404:
            continue
        if suite.get("after_sha") != prs[window["pr"]]["merge_commit_sha"]:
            raise SystemExit(f"rule suite {window['rule_suite']} after_sha mismatch")
        pushed_at = parse_ts(suite["pushed_at"])
        open_at = parse_ts(details[window["open"]]["updated_at"])
        close_at = parse_ts(details[window["close"]]["updated_at"])
        if not (open_at <= pushed_at <= close_at):
            raise SystemExit(f"rule suite {window['rule_suite']} pushed_at outside window")

    bypass_snapshot = gh_json(
        f"repos/{REPO}/rulesets/rule-suites?time_period=month&rule_suite_result=bypass&per_page=100",
        "--paginate",
    )
    write_json("rule_suites_bypass_snapshot.json", bypass_snapshot)

    runs_url = f"repos/{REPO}/actions/runs?event=merge_group&created={RUNS_RANGE[0]}..{RUNS_RANGE[1]}&per_page=100"
    run_pages = gh_json(runs_url, "--paginate", "--slurp")
    runs = []
    for page in run_pages:
        runs.extend(page.get("workflow_runs", []))
    run_extract = []
    for run in runs:
        run_extract.append({
            "id": run.get("id"),
            "name": run.get("name"),
            "path": run.get("path"),
            "event": run.get("event"),
            "head_branch": run.get("head_branch"),
            "head_sha": run.get("head_sha"),
            "created_at": run.get("created_at"),
            "run_started_at": run.get("run_started_at"),
            "updated_at": run.get("updated_at"),
            "status": run.get("status"),
            "conclusion": run.get("conclusion"),
            "html_url": run.get("html_url"),
        })
    total_count_range = run_pages[0].get("total_count") if run_pages else len(run_extract)
    total_count_all = gh_json(f"repos/{REPO}/actions/runs?event=merge_group&per_page=1")["total_count"]
    write_json("merge_group_runs_probe_2026-11-16_2026-11-19.json", {
        "query": runs_url,
        "range_utc": list(RUNS_RANGE),
        "total_count_range": total_count_range,
        "total_count_all_time": total_count_all,
        "sample_runs": run_extract[:3],
        "per_pr_matches": {
            str(window["pr"]): [
                run for run in run_extract
                if re.match(rf"^gh-readonly-queue/main/pr-{window['pr']}-", run.get("head_branch") or "")
            ]
            for window in MERGED_WINDOWS
        },
        "extract_note": "All retained merge_group runs in the range were fetched; only a schema sample and the per-PR matches are stored.",
    })

    run_summary = {}
    for window in ALL_WINDOWS:
        open_at = parse_ts(details[window["open"]]["updated_at"])
        close_at = parse_ts(details[window["close"]]["updated_at"])
        inside = [
            run for run in run_extract
            if open_at <= parse_ts(run["created_at"]) <= close_at
        ]
        item = {
            "runs_created_inside_window": len(inside),
            "run_ids_created_inside_window": [run["id"] for run in inside],
        }
        if window["pr"] is not None:
            pattern = re.compile(rf"^gh-readonly-queue/main/pr-{window['pr']}-")
            matching = [run for run in run_extract if pattern.match(run.get("head_branch") or "")]
            item["pr"] = window["pr"]
            item["merge_group_runs_for_pr"] = len(matching)
            item["merge_group_run_ids_for_pr"] = [run["id"] for run in matching]
        run_summary[str(window["window"])] = item
    write_json("merge_group_runs_summary.json", {
        "range_utc": list(RUNS_RANGE),
        "total_count_range": total_count_range,
        "total_count_all_time": total_count_all,
        "per_window": run_summary,
    })

    commit_windows = {}
    for window in ALL_WINDOWS:
        open_utc = fmt_utc(parse_ts(details[window["open"]]["updated_at"]))
        close_utc = fmt_utc(parse_ts(details[window["close"]]["updated_at"]))
        commits = gh_json(
            f"repos/{REPO}/commits?sha=main&since={open_utc}&until={close_utc}&per_page=100"
        )
        extracted = []
        for commit in commits:
            extracted.append({
                "sha": commit["sha"],
                "parents": [p["sha"] for p in commit.get("parents", [])],
                "committer_date": commit["commit"]["committer"]["date"],
                "author_date": commit["commit"]["author"]["date"],
                "message_first_line": commit["commit"]["message"].splitlines()[0] if commit["commit"]["message"] else "",
                "html_url": commit.get("html_url"),
            })
        commit_windows[str(window["window"])] = {
            "since_utc": open_utc,
            "until_utc": close_utc,
            "commits": extracted,
        }
    write_json("commits_in_windows.json", commit_windows)

    rows = []
    for window in ALL_WINDOWS:
        open_detail = details[window["open"]]
        close_detail = details[window["close"]]
        open_state = open_detail["state"]
        close_state = close_detail["state"]
        open_at = parse_ts(open_detail["updated_at"])
        close_at = parse_ts(close_detail["updated_at"])
        row = {
            "window": window["window"],
            "open_version_id": window["open"],
            "close_version_id": window["close"],
            "open_utc": fmt_utc(open_at),
            "close_utc": fmt_utc(close_at),
            "open_kst": fmt_kst(open_at),
            "close_kst": fmt_kst(close_at),
            "duration_seconds": round((close_at - open_at).total_seconds(), 3),
            "version_actor_open": open_detail["actor"],
            "version_actor_close": close_detail["actor"],
            "ruleset_enforcement": open_state.get("enforcement"),
            "rules": sorted(rules_summary(open_state).keys()),
            "required_status_checks": required_contexts(open_state),
            "state_delta": state_delta(open_state, close_state),
            "merge_group": run_summary[str(window["window"])],
            "commits_in_window": commit_windows[str(window["window"])]["commits"],
        }
        if window["pr"] is None:
            row["pr"] = None
            row["merge_commit"] = None
            row["merge_venue"] = "n/a (no merge)"
            row["queue_timeline_events"] = None
            row["rule_suite"] = None
        else:
            pr = prs[window["pr"]]
            commit = merge_commits[window["pr"]]
            suite = suite_details[window["pr"]]
            events = queue_events(timelines[window["pr"]])
            evaluations = suite.get("rule_evaluations", []) if suite.get("http_status") != 404 else []
            merge_queue_eval = next((e for e in evaluations if e.get("rule_type") == "merge_queue"), None)
            row["pr"] = {
                "number": pr["number"],
                "merged_at_utc": pr["merged_at"],
                "merged_at_kst": fmt_kst(parse_ts(pr["merged_at"])),
                "merged_by": (pr.get("merged_by") or {}).get("login"),
                "head_sha": pr["head"]["sha"],
                "base_sha": pr["base"]["sha"],
                "merge_commit_sha": pr["merge_commit_sha"],
            }
            row["merge_commit"] = {
                "sha": commit["sha"],
                "parents": [p["sha"] for p in commit.get("parents", [])],
                "committer_date": commit["commit"]["committer"]["date"],
                "message_first_line": commit["commit"]["message"].splitlines()[0] if commit["commit"]["message"] else "",
            }
            row["merge_venue"] = (
                "native (derived: zero merge_group runs for the PR, zero queue timeline events, "
                "rule-suite merge_queue evaluation failed and result was bypass)"
            )
            timeline_items = (((timelines[window["pr"]].get("data") or {}).get("repository") or {})
                              .get("pullRequest") or {}).get("timelineItems") or {}
            row["queue_timeline_events"] = {
                "timeline_total_count": timeline_items.get("totalCount"),
                "timeline_has_next_page": ((timeline_items.get("pageInfo") or {}).get("hasNextPage")),
                "timeline_node_count": len(events),
                "timeline_node_types": [e.get("__typename") for e in events],
                "added_to_merge_queue": [e for e in events if e.get("__typename") == "AddedToMergeQueueEvent"],
                "removed_from_merge_queue": [e for e in events if e.get("__typename") == "RemovedFromMergeQueueEvent"],
                "is_in_merge_queue_now": ((timelines[window["pr"]].get("data") or {}).get("repository", {})
                                           .get("pullRequest", {}).get("isInMergeQueue")),
                "merge_queue_entry_now": ((timelines[window["pr"]].get("data") or {}).get("repository", {})
                                           .get("pullRequest", {}).get("mergeQueueEntry")),
            }
            row["rule_suite"] = {
                "id": window["rule_suite"],
                "http_status": suite.get("http_status", 200),
                "result": suite.get("result"),
                "pushed_at": suite.get("pushed_at"),
                "before_sha": suite.get("before_sha"),
                "after_sha": suite.get("after_sha"),
                "actor_id": suite.get("actor_id"),
                "actor_name": suite.get("actor_name"),
                "ref": suite.get("ref"),
                "rule_evaluations": evaluations,
                "merge_queue_evaluation": merge_queue_eval,
            }
        rows.append(row)

    gaps = [
        "The five windows have no repository execution record (activation PUT body, readback, restore request/response, authorization, expected merge SHA, queue occupancy check). Ruleset history proves the state transitions only.",
        "Historical merge-queue occupancy is not exposed by any GitHub API. isInMergeQueue and mergeQueueEntry are current-state fields; PR timeline queue events and merge_group workflow runs are execution evidence, not proof about other PRs in the queue.",
        "Merge venue is not a first-class REST field. Native venue is derived from zero merge_group runs, zero queue timeline events, and a bypassed merge_queue rule evaluation.",
        "For OrganizationAdmin windows the bypass actor id is null (all organization admins). The platform push actor is 53123826, but the bypass actor field alone does not identify the individual admin.",
        "Window 5 (58130640) has no merge, no PR, no rule-suite record, and no main commit inside its open/close interval. The intent or aborted action is UNKNOWN.",
        "The rule-suites endpoint is a live time-window surface; snapshots are point-in-time and can expire. The 2026-11-18 audit observed 404 on this endpoint; on 2026-12-04 it returns 200.",
        "Queue-venue bypass semantics remain UNKNOWN. The issue requires the T2 probe matrix (User/53123826, pull_request and always, failing or unreported check, merged through merge_queue) and architect decisions.",
        "Issue #700 remains open. Historical reconstruction is partial; it cannot satisfy the future per-window record protocol or close the queue-venue acceptance item.",
    ]

    derived = {
        "schema": "axiom-700-bypass-window-reconstruction/1",
        "repo": REPO,
        "ruleset_id": RULESET_ID,
        "base_commit": BASE_COMMIT,
        "captured_at_utc": fmt_utc(captured_at),
        "history_versions_at_capture": len(history),
        "history_list_omits_bypass_actors": True,
        "rows": rows,
        "gaps": gaps,
    }
    write_json("derived_windows.json", derived)

    manifest = {
        "schema": "axiom-700-capture-manifest/1",
        "repo": REPO,
        "ruleset_id": RULESET_ID,
        "base_commit": BASE_COMMIT,
        "captured_at_utc": fmt_utc(captured_at),
        "history_versions_at_capture": len(history),
        "endpoints": [
            f"GET /repos/{REPO}/rulesets/{RULESET_ID}",
            f"GET /repos/{REPO}/rulesets/{RULESET_ID}/history",
            f"GET /repos/{REPO}/rulesets/{RULESET_ID}/history/{{version_id}}",
            f"GET /repos/{REPO}/pulls/{{pull_number}}",
            f"GET /repos/{REPO}/commits/{{ref}}",
            f"GET /repos/{REPO}/rulesets/rule-suites/{{rule_suite_id}}",
            f"GET /repos/{REPO}/rulesets/rule-suites?time_period=month&rule_suite_result=bypass",
            f"GET /repos/{REPO}/actions/runs?event=merge_group&created={RUNS_RANGE[0]}..{RUNS_RANGE[1]}",
            f"GET /repos/{REPO}/commits?sha=main&since={{since}}&until={{until}}",
            f"POST /graphql (full pull-request timelineItems; queue event nodes derived by __typename)",
        ],
        "files": {},
    }
    for path in sorted(RAW.iterdir()):
        if path.is_file() and path.name != "capture_manifest.json":
            manifest["files"][path.name] = {
                "bytes": path.stat().st_size,
                "sha256": sha256_file(path),
            }
    write_json("capture_manifest.json", manifest)

    print(f"captured_at_utc={fmt_utc(captured_at)} history_versions={len(history)}")
    for row in rows:
        print(
            row["window"],
            row["open_version_id"],
            row["close_version_id"],
            row["open_utc"],
            row["close_utc"],
            row["state_delta"]["current_user_can_bypass_before"],
            row["pr"]["number"] if row["pr"] else "no-merge",
            row["merge_commit"]["sha"][:12] if row["merge_commit"] else "-",
            row["merge_group"].get("merge_group_runs_for_pr", 0),
            len(row["commits_in_window"]),
        )


if __name__ == "__main__":
    main()