#!/usr/bin/env bash
# Print Feature-Crew cost by role for one session, one row per dispatch.
#
# Usage: scripts/cost-report.sh [--line | --pr <number>] <session>
#   Claude Code: ~/.claude/projects/<cwd-slug>/<session-id>.jsonl, or the
#                <session-id>/ directory beside it (subagents/agent-*.jsonl).
#   Copilot CLI: ~/.copilot/session-state/<session>/events.jsonl, or its directory.
#
# Columns: role, requested alias, recorded model(s), resumed turns, input,
# output, cache read, cache write, total. Claude Code sums usage once per
# .message.id (a record repeats a response's usage on every content block) and
# counts each later plain-text prompt to the same agent as a resumed turn.
# Copilot CLI records only subagent.completed totalTokens, so its components
# and resumed turns are n/a. A row with no known total prints ? and makes the
# run inconclusive. The last line sums the run; wall clock is the first to the
# last record timestamp read. A corrupt record or a path with no records exits
# non-zero instead of printing a partial table.
#
# --line prints only the `Cost:` line for a pull request. What it cannot read
# becomes ?, and it still exits 0, because a cost figure never blocks a merge.
# --pr also puts the line in that pull request's body, replacing an earlier one.
set -euo pipefail
LINE=0 PR=""
case "${1-}" in
  --line) LINE=1; shift ;;
  --pr) LINE=1; PR=${2-}; [ -n "$PR" ] || { echo "$0: --pr needs a number" >&2; exit 2; }; shift 2 ;;
esac
[ $# -eq 1 ] || { echo "usage: $0 [--line | --pr <number>] <session .jsonl, session dir, or Copilot events.jsonl>" >&2; exit 2; }
report() {
  python3 -I - "$1" "$LINE" <<'PY'
import glob, json, os, sys
from datetime import datetime

path, line_only = sys.argv[1], sys.argv[2] == "1"
COLS = ["role", "alias", "models", "resumed", "input", "output", "cache_read", "cache_write", "total"]
stamps = []

def cost_line(count, tokens, minutes, models):
    if isinstance(tokens, int):
        tokens = f"{tokens / 1e6:.1f}M" if tokens >= 999500 else f"{round(tokens / 1000)}k" if tokens >= 1000 else tokens
    print(f"Cost: {count} dispatches, ~{tokens} dispatch tokens, ~{minutes} min wall-clock, models: {models}")

def die(msg):
    print(f"cost-report: {msg}", file=sys.stderr)
    sys.exit(1)

def load(file):
    rows = []
    with open(file, encoding="utf-8") as fh:
        for n, line in enumerate(fh, 1):
            if not line.strip():
                continue
            try:
                rows.append(json.loads(line))
            except json.JSONDecodeError as exc:
                die(f"{file}:{n}: corrupt record ({exc.msg})")
    for obj in rows:
        ts = obj.get("timestamp")
        if ts:
            stamps.append(datetime.fromisoformat(ts.replace("Z", "+00:00")))
    return rows

def models_of(values):
    seen = []
    for v in values:
        v = v or "UNKNOWN"
        if v not in seen:
            seen.append(v)
    return "+".join(seen) if seen else "UNKNOWN"

def claude_row(file, role, alias, resumed):
    rec = load(file)
    usage, models, known = {}, [], True
    for obj in rec:
        # Serving models also appear in stream events and response envelopes,
        # the same fields gate-provenance.md reads.
        ev = obj.get("event") if isinstance(obj.get("event"), dict) else {}
        for holder in (ev.get("message"), ev.get("response"), ev, obj.get("response"), obj.get("data")):
            if isinstance(holder, dict) and isinstance(holder.get("model"), str) and holder["model"].strip():
                models.append(holder["model"])
        if obj.get("type") != "assistant":
            continue
        msg = obj.get("message") or {}
        models.append(msg.get("model"))
        u = msg.get("usage")
        need = ("input_tokens", "output_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")
        # Without a message id a repeated content block cannot be counted once.
        if not msg.get("id") or not isinstance(u, dict) or any(not isinstance(u.get(k), int) for k in need):
            known = False
            continue
        usage[msg["id"]] = [u[k] for k in need]
    turns = sum(1 for o in rec if o.get("type") == "user"
                and isinstance((o.get("message") or {}).get("content"), str))
    res = "-" if resumed is None else str(max(turns - 1, 0))
    if known and usage:
        parts = [sum(v[k] for v in usage.values()) for k in range(4)]
        nums = [str(p) for p in parts] + [str(sum(parts))]
        total = sum(parts)
    else:
        nums, total = ["?"] * 5, None
    first = min((o["timestamp"] for o in rec if o.get("timestamp")), default="")
    return first, [role, alias, models_of(models), res] + nums, total

def claude(main_file, session_dir):
    rows = []
    sub_dir = os.path.join(session_dir, "subagents")
    for meta_file in sorted(glob.glob(os.path.join(sub_dir, "agent-*.meta.json"))):
        if not os.path.isfile(meta_file[: -len(".meta.json")] + ".jsonl"):
            die(f"{meta_file}: record missing")
    for rec_file in sorted(glob.glob(os.path.join(sub_dir, "agent-*.jsonl"))):
        # A record whose meta file is missing still counts, as role unknown.
        meta_file = rec_file[: -len(".jsonl")] + ".meta.json"
        meta = {}
        if os.path.isfile(meta_file):
            try:
                meta = json.load(open(meta_file, encoding="utf-8"))
            except json.JSONDecodeError as exc:
                die(f"{meta_file}: corrupt meta ({exc.msg})")
        rows.append(claude_row(rec_file, meta.get("agentType") or "unknown", meta.get("model") or "-", True))
    main = None
    if os.path.isfile(main_file):
        main = claude_row(main_file, "main", "-", None)
    if main is None and not rows:
        die(f"{path}: no Claude Code session records found")
    rows.sort(key=lambda r: r[0])
    out = ([main[1]] if main else []) + [r[1] for r in rows]
    main_total = "n/a" if main is None else ("?" if main[2] is None else str(main[2]))
    totals = [r[2] for r in rows]
    # Without the main record the PM's tokens and time are missing.
    unknown = any(t is None for t in totals) or main_total in ("?", "n/a")
    return out, len(rows), (None if any(t is None for t in totals) else sum(totals)), main_total, unknown

def copilot(events_file):
    ev = load(events_file)
    calls, order = {}, []
    # A dispatch is a task call or any subagent event, so a completion whose
    # start event is missing still counts.
    for e in ev:
        d = e.get("data") or {}
        is_task = e.get("type") == "tool.execution_start" and d.get("toolName") == "task"
        if not (is_task or e.get("type") in ("subagent.started", "subagent.completed")):
            continue
        cid = d.get("toolCallId")
        if cid not in calls:
            calls[cid] = {"role": "unknown", "alias": "-", "models": [], "total": None}
            order.append(cid)
        if is_task:
            args = d.get("arguments") or {}
            calls[cid]["alias"] = args.get("model") or "-"
            if calls[cid]["role"] == "unknown":
                calls[cid]["role"] = args.get("agent_type") or "unknown"
    for e in ev:
        d = e.get("data") or {}
        cid = d.get("toolCallId") if e.get("type", "").startswith("subagent.") else d.get("parentToolCallId")
        if cid not in calls or e.get("type") not in ("subagent.started", "subagent.completed", "assistant.message"):
            continue
        c = calls[cid]
        if e["type"] in ("subagent.started", "subagent.completed") and d.get("agentName") and (
                c["role"] == "unknown" or e["type"] == "subagent.started"):
            c["role"] = d["agentName"]
        c["models"].append(d.get("model"))
        if e["type"] == "subagent.completed" and isinstance(d.get("totalTokens"), int):
            c["total"] = d["totalTokens"]
    if not order:
        die(f"{events_file}: no Copilot CLI task dispatches found")
    out = []
    for cid in order:
        c = calls[cid]
        total = "?" if c["total"] is None else str(c["total"])
        out.append([c["role"], c["alias"], models_of(c["models"])] + ["n/a"] * 5 + [total])
    totals = [calls[c]["total"] for c in order]
    unknown = any(t is None for t in totals)
    return out, len(order), (None if unknown else sum(totals)), "n/a", unknown

if os.path.isdir(path) and os.path.isfile(os.path.join(path, "events.jsonl")):
    result = copilot(os.path.join(path, "events.jsonl"))
elif os.path.basename(path) == "events.jsonl" and os.path.isfile(path):
    result = copilot(path)
elif os.path.isdir(path):
    result = claude(path.rstrip("/") + ".jsonl", path)
elif path.endswith(".jsonl") and os.path.isfile(path):
    result = claude(path, path[: -len(".jsonl")])
else:
    die(f"{path}: no session records found")

rows, count, dispatch_total, main_total, unknown = result
wall = round((max(stamps) - min(stamps)).total_seconds()) if stamps else "?"
if line_only:
    models = dict.fromkeys(m for r in rows if r[0] != "main" for m in r[2].split("+"))
    cost_line(count, "?" if dispatch_total is None else dispatch_total,
              "?" if wall == "?" else round(wall / 60), " + ".join(models) or "none")
    sys.exit(0)
print("\t".join(COLS))
for r in rows:
    print("\t".join(r))
print("\t".join(["run", f"dispatches={count}",
                 f"dispatch_total={'?' if dispatch_total is None else dispatch_total}",
                 f"main_total={main_total}", f"wall_clock_s={wall}",
                 f"status={'inconclusive' if unknown or wall == '?' else 'conclusive'}"]))
PY
}
[ "$LINE" = 1 ] || { report "$1"; exit; }
line=$(report "$1") || line='Cost: ? dispatches, ~? dispatch tokens, ~? min wall-clock, models: ?'
printf '%s\n' "$line"
[ -n "$PR" ] || exit 0
if ! body=$(gh pr view "$PR" --json body --jq .body) \
  || ! printf '%s\n\n%s\n' "$(printf '%s\n' "$body" | sed '/^Cost: [0-9?]* dispatches, ~[0-9.kM?]* dispatch tokens, ~[0-9?]* min wall-clock, models: /d')" "$line" | gh pr edit "$PR" --body-file - >/dev/null; then
  echo "cost-report: could not update pull request $PR; add the line by hand" >&2
fi
