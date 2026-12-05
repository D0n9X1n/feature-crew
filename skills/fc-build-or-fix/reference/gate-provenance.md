# Gate provenance

Use the canonical selector in [../SKILL.md](../SKILL.md); this reference explains its evidence, not a second selector. A requested alias and a successful dispatch are not proof of which model answered.

## Read the record

Capture the `agentId` from the Agent result and locate `~/.claude/projects/<cwd-slug>/<session-id>/subagents/agent-<agentId>.jsonl`. The main session's own record is `~/.claude/projects/<cwd-slug>/<session-id>.jsonl`; use it for artifacts authored inline. Resolve the actual project slug and session id from this harness, not a guessed directory or another session's record. A harness without this record needs its own per-dispatch record of the answering model; without one, provenance is unknown.

Assistant entries carry `.message.model`, the model that answered. Select the authoring or review turns for the artifact, including resumed turns; retain every distinct model id per role so a fallback is not hidden by the final answer. Only `Agent` or `Workflow` calls made to produce or change the artifact contribute to its author set. Gate reviews, validators and refuters, and their children, stay in reviewer sets when they only report findings, even if their calls sit in the main-session record; using their findings in a later fix does not make them authors. A call that changes the artifact is an authoring contributor, whoever made it; if it also reviewed, keep it in both sets. Read each relevant authoring or review child record recursively, including forked `Skill` runs. A child record that cannot be found or read makes provenance unknown: for an author, the gate is unsatisfied; for a reviewer, that review fails its checks and the selector's failover applies. A `Skill` call without a fork stays in the same record. For a record dedicated to one artifact and role, inspect its complete record and relevant child records; for a mixed main-session record, select the role's relevant turns before applying this query:

```bash
jq -r 'select(.type=="assistant") | .message.model // "UNKNOWN"' "$record" | sort | uniq -c
```

Match `.toolUseId` in child `agent-<agentId>.meta.json` to the spawning `Agent` tool_use `.id` in the parent record, then read the matching `agent-<agentId>.jsonl`. List candidate call ids with `jq -r 'select(.type=="assistant") | .message.content[]? | select(.type=="tool_use" and (.name=="Agent" or .name=="Workflow")) | .id' "$record"`; classify their tasks before assigning child models to a set. This child-record link has been observed for depth-1 `Agent` calls only; `Workflow` children and depth 2 or greater have not been observed. If this link cannot locate a contributor record, provenance is unknown, with the same author and reviewer outcomes.

`agent-<agentId>.meta.json` carries `.model`, the requested alias, not runtime evidence; `.agentType` names the agent type. Do not use either as a substitute for assistant entries. Save the record path, role, spawning call id and relevant turn boundaries in the audit envelope, alongside requested aliases and all observed ids. An unreadable record means unknown provenance; so does a missing/empty model, no assistant entries, or an incomplete record. This internal, undocumented format may change: fail closed rather than accepting an alias or a reviewer's self-report. `/tasks` and substitution warnings can help locate discrepancies, but do not replace the recorded evidence. On a refusal in Claude Code, inspect refusal metadata with `jq -c 'select((.type=="assistant" and (((.message.stop_reason//.stop_reason//"")|tostring|test("refusal|content[_-]?filter|guardrail|safety|safeguard";"i")) or ((.message.stop_details.type//"")|tostring|test("refusal|content[_-]?filter|guardrail|safety|safeguard";"i")) or (.isApiErrorMessage==true and any((.message.content//[])[]?; (type=="object") and ((.text//"")|tostring|test("refusal|content[_ -]?filter|guardrail|safety|safeguard";"i")))))) or ((.error//.message.error//"")|tostring|test("refusal|content[_-]?filter|guardrail|safety|safeguard";"i"))) | {refusing:(.message.model//"UNKNOWN"),synthetic:(.isApiErrorMessage//false),reason:(.message.stop_reason//.stop_reason//.error//.message.error//"unknown"),recommended:(if .type=="assistant" and (.isApiErrorMessage//false)!=true and (.error==null) and (.message.error==null) and .message.stop_reason=="refusal" then (.message.stop_details.recommended_model//null) else null end)}' "$record"` and prior output or tool calls with `jq -r '(select(.type=="assistant" and (.isApiErrorMessage//false)!=true) | if (.message.content|type)!="array" then "MISSING_CONTENT" else (.message.content[] | select(((type=="object") and (.type=="thinking" or .type=="redacted_thinking" or (.type=="text" and (.text|type=="string") and (.text|length==0)))) | not) | (if type=="object" then (.type//"UNKNOWN") else type end)) end), (select(.type=="user" and (.message.content|type)=="array") | .message.content[] | select((type=="object") and (.type=="tool_result")) | .type)' "$record"`: both queries must exit 0, at least one non-synthetic refusal entry must exist and every non-synthetic refusal entry must supply the same non-empty `recommended` destination, and the second query must print nothing, or retry is forbidden.

## Copilot CLI record

Copilot CLI records each session in `~/.copilot/session-state/<session>/events.jsonl`; resolve this session's file, never another's. Request the reviewer with the `task` tool's `model` argument. Its `tool.execution_start` event, `toolName` is `task`, carries the dispatch's `toolCallId`. List every model that answered that dispatch:

```bash
jq -r --arg call "$call" 'select(((.type=="subagent.started" or .type=="subagent.completed") and .data.toolCallId==$call) or (.type=="assistant.message" and .data.parentToolCallId==$call)) | .data.model // "UNKNOWN"' "$events" | sort -u
```

A `task` or `skill` call inside the dispatch is the canonical rule's Agent or Skill call; this must print nothing:

```bash
jq -r --arg call "$call" 'select(.type=="tool.execution_start" and .data.parentToolCallId==$call and (.data.toolName=="task" or .data.toolName=="skill")) | .data.toolName' "$events"
```

The dispatch must have completed; this must print its call id:

```bash
jq -r --arg call "$call" 'select(.type=="subagent.completed" and .data.toolCallId==$call) | .data.toolCallId' "$events"
```

A missing or unreadable file, no `subagent.completed` event for the dispatch, or an `UNKNOWN` model leaves provenance unknown: the review fails its checks, so the selector's failover applies, and GATE UNSATISFIED when no candidate is left. For cost telemetry, use `subagent.completed` `totalTokens`.

## Candidates and families

- Build the candidate list only from local model lists and APIs. Claude Code: each alias the Agent `model` parameter accepts, resolved through `ANTHROPIC_DEFAULT_<ALIAS>_MODEL`. An alias with no override is still a candidate, requested by alias; its family is provisional, so it ranks after every candidate of known family, its first dispatch is a real review whose record is checked before the verdict counts, and that record fixes its family for this session. Copilot CLI: the models its `task` tool accepts and `~/.copilot/providers.json` `.models[].id`. When a base URL is configured, keep only ids its `GET /v1/models` serves; an unresolved alias has no id and stays, provisional. Compare ids case-folded, with `.` and `-` between digits treated as equal; aliases that resolve to one id count once. An API-listed id that no harness entry can request is reported, not a candidate. Rank by the user's declared order, else your judgment by tier and version, recorded with its reason.
- A family is a model line, derived by rule, never a table: strip any routing prefix (`vendor/`, `region.vendor.`) and any `[...]` or `@...` suffix; the family is the leading name words before the first word that starts with a digit. Version or context suffixes do not create a new family. Two families are the same when equal or when one is a word prefix of the other, so a bare vendor id collides with every line of that vendor and fails closed. An id with no name word is unmapped and never qualifies. Never infer a family from the requested alias or a list entry; the record decides.
- Keep the author family set separate from each reviewer's set. Authoring children join the author family set at every depth, according to their task rather than the parent record. Children doing review join the set for that reviewer at every depth, not the author set unless they changed the artifact. Every model in a reviewer set must be known and outside the author family set. Do not cherry-pick the last model after a fallback or omit a child's model because delegation was forbidden.
- Keep this session's observed alias-to-model bindings with the records. Use them for the selector's collision check and failover; never generalize an alias mapping across sessions. Record an acceptable substitution even when the review otherwise passes.

## Environment assumptions

- In Claude Code, require version **≥2.1.251**. Resolution is per-invocation `model` → agent frontmatter `model` → `CLAUDE_CODE_SUBAGENT_MODEL` → main model. Earlier versions let the environment variable override an explicit dispatch. Keep role and skill frontmatter unpinned; pin authoring and review calls instead.
- In Claude Code, require `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` **unset**. When enabled (v2.1.257+), it ignores agent model fields and prevents a per-invocation model override. If these Claude Code prerequisites cannot be verified, stop the gate; do not change the user's settings to force compliance.
- `availableModels` can substitute an allowed version in the requested family, or an inherited model when that family is unavailable. A successful call does not establish the requested family ran.
- Configured fallback chains may switch models during a run without failing the call. Inspect the full set of recorded assistant models after completion.
- With alias-remapping gateways, an alias may resolve to another family or provider. Treat aliases only as requests and apply the selector to the recorded ids; a verified third-family substitution stands on non-refusal dispatches and is logged (on a refusal retry, the recorded model must match the provider-authorized destination). Current CLI limits for goal-mode refusal retries: observed Claude Code (2.1.332) records `stop_details: null` on local/synthetic safeguard stops and `Agent` aliases cannot guarantee the destination across remapping gateways, `availableModels`, or fallback chains; Copilot CLI `events.jsonl` does not expose `stop_details.recommended_model`. Until a harness exposes both trusted authorization metadata and a route guaranteed to that destination before sending, goal-mode refusal retries fail closed with zero alternate dispatches.

Sources: [subagent model resolution and restrictions](https://code.claude.com/docs/en/sub-agents#choose-a-model), [subagent API fallbacks](https://code.claude.com/docs/en/sub-agents#api-errors-in-subagents). Transcript paths and fields above are observed harness internals, not a documented API guarantee.
