#!/usr/bin/env bash
# Check what a hard-gate review's record proves: which models answered, whether
# any shares the author's family, and whether the reviewer delegated.
#
# Usage:
#   verify-review.sh <record> --author-family <family>... [--call <toolCallId>]
#   verify-review.sh --vote <record> [--call <toolCallId>]
#   verify-review.sh --models <record> [--call <toolCallId>]
#
#   Claude Code record: .../<session-id>/subagents/agent-<agentId>.jsonl
#   Copilot CLI record: ~/.copilot/session-state/<session>/events.jsonl or its
#                       directory, with --call set to the dispatch's toolCallId
#
# The last line is PASS (exit 0) or GATE UNSATISFIED: <reason> (exit 1). A
# missing, truncated, or unfinished record, or an unknown model, never passes.
# --vote makes the same checks for one preview vote, which may come from the
# author's own family. --models prints `model | family` per serving model, for an author's record.
# Choosing the reviewer stays with the dispatcher.
set -euo pipefail
command -v python3 >/dev/null 2>&1 || { echo "GATE UNSATISFIED: python3 is needed to read the record"; exit 1; }
exec python3 -I - "$@" <<'PY'
import glob, json, os, re, sys

USAGE = "usage: verify-review.sh (<record> --author-family <family>... | --vote <record> | --models <record>) [--call <id>]"
PLACEHOLDERS = {"unknown", "synthetic", "none", "null", "default", "inherit", "auto"}
FORBIDDEN = {"Agent", "Skill", "Workflow", "Task", "task", "skill"}
CALLS = {"tool_use", "server_tool_use", "function_call"}

def usage(why):
    print(f"verify-review: {why}\n{USAGE}", file=sys.stderr)
    sys.exit(2)

record = call = None
authors, only_models, vote = [], False, False
args = sys.argv[1:]
while args:
    a = args.pop(0)
    if a == "--models":
        only_models = True
    elif a == "--vote":
        vote = True
    elif a in ("--author-family", "--call"):
        if not args or not args[0].strip():
            usage(f"missing value for {a}")
        if a == "--call":
            call = args.pop(0)
        else:
            authors.append(args.pop(0).strip().lower())
    elif a.startswith("-") or record is not None:
        usage(f"unexpected argument {a}")
    else:
        record = a
if record is None:
    usage("a record is required")
if vote + only_models + bool(authors) != 1:
    usage("give exactly one of --author-family, --vote, and --models")

def gate(reason):
    print(f"GATE UNSATISFIED: {reason}")
    sys.exit(1)

def family(model):
    """The leading name words before the first word that starts with a digit."""
    name = re.sub(r"[\[@].*$", "", model.strip().lower()).rsplit("/", 1)[-1]
    while re.match(r"[a-z-]+\.", name):
        name = name.split(".", 1)[1]
    words = []
    for word in name.split("-"):
        if not re.match(r"[a-z]", word):
            break
        words.append(word)
    return "" if words and words[0] in PLACEHOLDERS else "-".join(words)

if any(family(a) != a for a in authors):
    usage("an author family is the leading name words of a model id, such as claude-opus")

def same(a, b):
    a, b = a.split("-"), b.split("-")
    n = min(len(a), len(b))
    return a[:n] == b[:n]

def load(path):
    try:
        with open(path, encoding="utf-8") as fh:
            rows = [json.loads(line) for line in fh if line.strip()]
    except (OSError, ValueError) as exc:
        gate(f"unreadable record {path} ({exc.__class__.__name__})")
    if not rows or not all(isinstance(r, dict) for r in rows):
        gate(f"unreadable record {path} (no usable entries)")
    return rows

def dig(obj, *keys):
    for key in keys:
        obj = obj.get(key) if isinstance(obj, dict) else None
    return obj

def blocks_of(path, value):
    """Content blocks; an unexpected shape could hide a call, so it stops here."""
    if value is None or isinstance(value, str):
        return []
    if not isinstance(value, list) or not all(isinstance(b, dict) for b in value):
        gate(f"unreadable record {path} (content in an unknown shape)")
    return value

def names_of(path, calls):
    """Tool names; a call that does not say what it called proves nothing."""
    if not all(isinstance(name, str) and name.strip() for name in calls):
        gate(f"unreadable record {path} (a tool call without a name)")
    return calls

def claude(path):
    models, calls, finished = [], [], False
    for row in load(path):
        blocks = []
        if row.get("type") == "assistant":
            models.append(dig(row, "message", "model"))
            blocks = blocks_of(path, dig(row, "message", "content"))
            finished = dig(row, "message", "stop_reason") in ("end_turn", "stop_sequence")
        elif row.get("type") == "user":
            finished = False  # a new request or a tool result still needs its answer
        elif row.get("type") == "stream_event":
            if dig(row, "event", "type") in ("message_start", "response.created"):
                finished = False
            blocks = blocks_of(path, [b for b in (dig(row, "event", "content_block"), dig(row, "event", "item")) if b is not None])
            blocks += blocks_of(path, dig(row, "event", "message", "content"))
            blocks += blocks_of(path, dig(row, "event", "response", "output"))
        for keys in (("event", "message", "model"), ("event", "response", "model"), ("event", "model"),
                     ("response", "model"), ("data", "model")):
            if dig(row, *keys) is not None:
                models.append(dig(row, *keys))
        used = [b for b in blocks if b.get("type") in CALLS]
        names_of(path, [b.get("name") for b in used])
        calls += [(b["name"], b.get("id") or b.get("call_id")) for b in used if b["name"] in FORBIDDEN]
    # A delegated call already fails the review; its record shows who answered.
    children = []
    for meta in glob.glob(os.path.join(glob.escape(os.path.dirname(path)), "agent-*.meta.json")):
        try:
            with open(meta, encoding="utf-8") as fh:
                parent = json.load(fh).get("toolUseId")
        except (OSError, ValueError, AttributeError):
            continue
        child = meta[: -len(".meta.json")] + ".jsonl"
        if parent and parent in [c[1] for c in calls] and os.path.isfile(child):
            children += claude(child)[0]
    return models, [c[0] for c in calls], finished, children

def copilot(path):
    if call is None:
        usage("a Copilot CLI record needs --call")
    models, calls, finished, seen = [], [], False, False
    for row in load(path):
        data, kind = row.get("data") or {}, row.get("type")
        if not isinstance(data, dict):
            gate(f"unreadable record {path} (data in an unknown shape)")
        mine, inside = data.get("toolCallId") == call, data.get("parentToolCallId") == call
        seen = seen or mine or inside
        if kind in ("subagent.started", "subagent.completed") and mine or kind == "assistant.message" and inside:
            models.append(data.get("model"))
        if kind == "subagent.completed" and mine:
            finished = True
        elif kind == "subagent.started" and mine or kind in ("assistant.message", "tool.execution_start") and inside:
            finished = False  # work after a completion is a new turn
        if kind == "tool.execution_start" and inside:
            calls += [name for name in names_of(path, [data.get("toolName")]) if name in FORBIDDEN]
    if not seen:
        gate(f"unreadable record {path} (no dispatch {call})")
    return models, calls, finished, []

if os.path.isdir(record):
    record = os.path.join(record, "events.jsonl")
found, calls, finished, children = (copilot if os.path.basename(record) == "events.jsonl" else claude)(record)
models = list(dict.fromkeys(m if isinstance(m, str) and family(m) else "UNKNOWN" for m in found))
if only_models:
    if not models or "UNKNOWN" in models:
        gate("unknown model")
    for m in models:
        print(f"{m} | {family(m)}")
    sys.exit(0)
families = list(dict.fromkeys(family(m) for m in models if m != "UNKNOWN"))
print("models:", ", ".join(models) or "none")
print("families:", ", ".join(families) or "none")
print("forbidden calls:", ", ".join(calls) or "none")
for m in dict.fromkeys(m or "UNKNOWN" for m in children):
    print("child:", m)
if calls:
    gate(f"forbidden call: {', '.join(dict.fromkeys(calls))}")
if not models or "UNKNOWN" in models:
    gate("unknown model")
clash = [f for f in families if any(same(f, a) for a in authors)]
if vote and len({re.sub(r"[\[@].*$", "", m.lower()) for m in models}) != 1:
    gate(f"a vote needs one model: {', '.join(models)}")
if clash and not vote:
    gate(f"same family as the author: {', '.join(clash)}")
if not finished:
    gate("the review did not finish")
print("PASS")
PY
