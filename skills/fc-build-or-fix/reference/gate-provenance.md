# Gate provenance

Use the canonical selector in [../SKILL.md](../SKILL.md); this reference explains its evidence, not a second selector. A requested alias and a successful dispatch are not proof of which model answered.

## Read the record

Use the returned `agentId` to find `~/.claude/projects/<cwd-slug>/<session-id>/subagents/agent-<agentId>.jsonl`. For inline work read `~/.claude/projects/<cwd-slug>/<session-id>.jsonl`. Use this harness’s project and session, never a guessed path. A harness without this record needs its own per-dispatch record of the answering model; without one, provenance is unknown.

Assistant entries carry `.message.model`, the model that answered. Include serving model IDs from stream events and response envelopes too; requested model IDs are not evidence. Select the authoring or review turns for the artifact, including resumed turns; retain every distinct model id per role so a fallback is not hidden by the final answer. Only `Agent` or `Workflow` calls made to produce or change the artifact contribute to its author set. A discarded authoring attempt joins the author set unless its record and workspace state prove zero artifact changes (no edits, writes, or adopted output); a missing or unreadable failed-attempt record cannot prove zero changes, so author provenance stays unknown (GATE UNSATISFIED). Gate reviews, validators and refuters, and their children, stay in reviewer sets when they only report findings, even if their calls sit in the main-session record; using their findings in a later fix does not make them authors. A call that changes the artifact is an authoring contributor, whoever made it; if it also reviewed, keep it in both sets. Read each relevant authoring or review child record recursively, including forked `Skill` runs. A child record that cannot be found or read makes provenance unknown: for an author, the gate is unsatisfied; for a reviewer, that review fails its checks and the selector's failover applies. A `Skill` call without a fork stays in the same record. For a record dedicated to one artifact and role, inspect its complete record and relevant child records; for a mixed main-session record, select the role's relevant turns before applying this query:

```bash
jq -r '(if .type=="assistant" then (.message.model // "UNKNOWN") else empty end), (.event.message.model?, .event.response.model?, .event.model?, .response.model?, .data.model? | select(.!=null)) | if type=="string" and test("\\S") then . else "UNKNOWN" end' "$record" | sort | uniq -c
```

Match `.toolUseId` in child `agent-<agentId>.meta.json` to the spawning `Agent` tool_use `.id` in the parent record, then read the matching `agent-<agentId>.jsonl`. List candidate call ids with `jq -r '(if .type=="assistant" then .message.content[]? elif .type=="stream_event" then (.event.content_block?,.event.item?,.event.message.content[]?,.event.response.output[]?) else empty end) | objects | select((.type|IN("tool_use","server_tool_use","function_call")) and (.name|IN("Agent","Skill","Workflow","task","skill"))) | .id // .call_id // "UNKNOWN"' "$record" | sort -u`; classify their tasks before assigning child models to a set. In a gate review any such call disqualifies the verdict, including a call observed only in a stream. This child-record link has been observed for depth-1 `Agent` calls only; `Workflow` children and depth 2 or greater have not been observed. If this link cannot locate a contributor record, provenance is unknown, with the same author and reviewer outcomes.

`agent-<agentId>.meta.json` carries `.model`, the requested alias, not runtime evidence; `.agentType` names the agent type. Do not use either as a substitute for assistant entries. Save the record path, role, spawning call id and relevant turn boundaries in the audit envelope, alongside requested aliases and all observed ids. An unreadable record means unknown provenance; so does a missing/empty model, no assistant entries, or an incomplete record. This internal, undocumented format may change: fail closed rather than accepting an alias or a reviewer's self-report. `/tasks` and substitution warnings can help locate discrepancies, but do not replace the recorded evidence.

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
- Keep the author family set separate from each reviewer's set. Authoring children join the author family set at every depth, according to their task rather than the parent record. Children doing review join the set for that reviewer at every depth, not the author set unless they changed the artifact. Every model in a reviewer set must be known and outside the author family set. Do not cherry-pick the last model after a fallback or omit a child's model because delegation was forbidden. Exclude a discarded authoring attempt only when its record and workspace state prove zero artifact changes; keep every distinct serving model recorded within any contributing attempt.
- Keep this session's observed alias-to-model bindings with the records. Use them for the selector's collision check and failover; never generalize an alias mapping across sessions. Record an acceptable substitution even when the review otherwise passes.

## Environment assumptions

- In Claude Code, require version **≥2.1.251**. Resolution is per-invocation `model` → agent frontmatter `model` → `CLAUDE_CODE_SUBAGENT_MODEL` → main model. Earlier versions let the environment variable override an explicit dispatch. Keep role and skill frontmatter unpinned; pin authoring and review calls instead.
- In Claude Code, require `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` **unset**. When enabled (v2.1.257+), it ignores agent model fields and prevents a per-invocation model override. If these Claude Code prerequisites cannot be verified, stop the gate; do not change the user's settings to force compliance.
- `availableModels` can substitute an allowed version in the requested family, or an inherited model when that family is unavailable. A successful call does not establish the requested family ran.
- Configured fallback chains and native harness safety-classifier fallbacks may switch models during a run without surfacing a failure to the dispatcher. Dispatcher clean-slate and mid-edit-stop rules apply only to failures surfaced to the dispatcher; inspect the full set of recorded assistant models after completion.
- With alias-remapping gateways, an alias may resolve to another family or provider. Treat aliases only as requests and apply the selector to the recorded ids; a verified third-family substitution stands and is logged.

Sources: [subagent model resolution and restrictions](https://code.claude.com/docs/en/sub-agents#choose-a-model), [subagent API fallbacks](https://code.claude.com/docs/en/sub-agents#api-errors-in-subagents). Transcript paths and fields above are observed harness internals, not a documented API guarantee.
