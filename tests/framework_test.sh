#!/usr/bin/env bash
# Feature-Crew framework self-test.
#
# Scope note: this harness is dev-only tooling and is not installed by either
# installer. The cross-platform parity rule covers *shipped* artifacts
# (install.sh / install.ps1); T10 is what enforces it.
#
# WHAT THIS SUITE CANNOT DO
#
# Assertions over prose (T7a, T7b, T8, T9) check that a rule is PRESENT. They
# cannot check that it still MEANS what it meant. Mutation audits confirmed
# this directly: reversing "ask one question at a time" to "never ask one
# question at a time", or negating a skill's positive trigger, leaves every
# keyword in place and the suite green.
#
# Adding negation patterns loses an arms race with paraphrase -- there is
# always another way to invert a sentence. Where a rule's meaning is
# load-bearing AND mechanically checkable, the assertion parses or executes
# instead of grepping: T5 parses YAML, T16 parses frontmatter, T17 asserts
# encoding arguments, T18/T22/T27 run the installer, T20/T21 mutate and
# re-run. Those hold under mutation. The prose checks are regression alarms
# for accidental deletion, not proof of semantic correctness -- that remains a
# human review job, and this comment exists so a green run is not mistaken for
# it.
#
# Run: bash tests/framework_test.sh
#      FC_STRICT=1 bash tests/framework_test.sh   # skips become failures (CI)

set -uo pipefail
cd "$(dirname "$0")/.."

PASS=0
FAIL=0
SKIP=0
ok()   { printf '  ok    %s\n' "$1"; PASS=$((PASS + 1)); }
bad()  { printf '  FAIL  %s\n' "$1"; printf '        %s\n' "$2"; FAIL=$((FAIL + 1)); }
# A skipped assertion is not a passing one. Counting it as ok means the suite
# reports green while the thing it claims to check never ran -- the same shape
# as the vacuous T10/T15 bugs. FC_STRICT=1 (set in CI) turns skips into
# failures, so a missing dependency cannot silently drop coverage.
skip() {
  if [ "${FC_STRICT:-0}" = "1" ]; then
    printf '  FAIL  %s\n' "$1"; printf '        skipped under FC_STRICT=1\n'; FAIL=$((FAIL + 1))
  else
    printf '  skip  %s\n' "$1"; SKIP=$((SKIP + 1))
  fi
}

SKILL_NAMES=(fc-research fc-grill-me fc-brainstorm fc-debug fc-explain fc-build-or-fix fc-review fc-second-opinion fc-update fc-ship fc-clean)
ROLE_AGENTS=(fc-pm fc-architect fc-developer fc-qa-spec fc-qa-code fc-tech-lead fc-designer)

skill_files() { find skills -name 'SKILL.md' | sort; }

framework_files() {
  find agents -name '*.md'
  find skills -name '*.md'
  printf '%s\n' README.md .claude/CLAUDE.md hooks/routing.json
}

echo "== Feature-Crew framework tests =="

# ---------------------------------------------------------------- T1
# Orchestration cap, redefined: pm.md + EVERY SKILL.md (not just build-or-fix).
# The old wording named only two files, so new skills could add orchestration
# text without ever touching the cap.
orch=$( { echo agents/fc-pm.md; skill_files; } | xargs wc -l | tail -1 | awk '{print $1}')
if [ "${orch:-99999}" -le 600 ]; then
  ok "T1 orchestration (pm.md + all SKILL.md) = ${orch} <= 600"
else
  bad "T1 orchestration cap" "pm.md + all SKILL.md = ${orch}, cap 600"
fi

# ---------------------------------------------------------------- T2
# Baseline raised from 1223 to 1251 for /fc-clean by explicit user override
# (framework-cap-override, 2026-10-24), then from 1251 to 1289 for the Ponytail
# and Impeccable practices (framework-cap-override, 2026-11-09: the user
# approved a large budget). It is the new total + 1: any growth needs another
# override. v6.6.0 (#83-#85) shrank the total to 1286 and v6.12.0 to 1255, so
# the ratchet tightens to 1256.
total=$(framework_files | xargs wc -l | tail -1 | awk '{print $1}')
if [ "${total:-99999}" -le 1500 ] && [ "${total:-99999}" -lt 1256 ]; then
  ok "T2 framework total = ${total} (<=1500, and < 1256 baseline)"
else
  bad "T2 framework total" "total=${total}; need <=1500 AND <1256 (baseline before this change)"
fi
# Lines are long here, so words are capped too: v6.12.0 added its rules (#115 to
# #135) by moving mechanics into scripts, without growing the text.
words=$(framework_files | xargs cat | wc -w | tr -d ' ')
gate_words=$(cat skills/fc-build-or-fix/reference/gates-and-dispatch.md skills/fc-build-or-fix/reference/gate-provenance.md | wc -w | tr -d ' ')
if [ "${words:-99999}" -le 17822 ] && [ "${gate_words:-99999}" -lt 2780 ]; then
  ok "T2 framework words = ${words} (<= 17822), gate references = ${gate_words} (< 2780)"
else
  bad "T2 framework words" "total=${words} (cap 17822), gate references=${gate_words} (must stay below 2780)"
fi

# ---------------------------------------------------------------- T3
# The hot path must remain tightly ratcheted -- this file is paid for on every
# build/fix request, including Just Do It work.
if [ -f skills/fc-build-or-fix/SKILL.md ]; then
  bof=$(wc -l < skills/fc-build-or-fix/SKILL.md)
  if [ "$bof" -le 128 ]; then
    ok "T3 fc-build-or-fix/SKILL.md = ${bof} lines (<= 128 ratchet)"
  else
    bad "T3 hot path exceeded ratchet" "fc-build-or-fix/SKILL.md = ${bof}, cap 128"
  fi
else
  bad "T3 hot path" "skills/fc-build-or-fix/SKILL.md missing"
fi

# ---------------------------------------------------------------- T4
# git grep, not grep -r: a bare recursive grep walks into .claude/worktrees/,
# vendored copies, and stray checkouts, then reports their contents as ours.
#
# No pathspec exclusion. There is no CHANGELOG.md -- the GitHub release body is
# the changelog, so no tracked file legitimately names a removed model string.
# The exclusion this line used to carry would now be a permanent hiding place.
stale=$(git grep -lE 'gpt-5\.5|claude-opus-4\.7|degraded \(same-vendor\)' -- '*.md' 2>/dev/null || true)
if [ -z "$stale" ]; then
  ok "T4 no stale model strings"
else
  bad "T4 stale model strings" "$(echo "$stale" | tr '\n' ' ')"
fi

# ---------------------------------------------------------------- T5
# The plugin loads agents/*.md as committed, so their frontmatter is the
# contract. No role carries a model key: hard-gate dispatchers select an
# explicit override from artifact-author provenance. The six dispatched roles
# carry a least-privilege tools allowlist, which both Claude Code and Copilot
# CLI enforce, plus disallowedTools: Agent, Skill, which Claude Code also
# enforces. fc-pm runs as the main session and is unrestricted.
#
# This parses YAML rather than grepping lines: duplicate keys resolve silently
# to the last value, so reject duplicate keys outright before checking the
# resolved mapping.
validate_role_frontmatter() {
  python3 - "$1" <<'PY'
import sys, re, glob, os, yaml
review = {"Read", "Grep", "Glob", "Bash", "WebFetch", "WebSearch", "TodoWrite"}
want = {"fc-pm": None, "fc-architect": review, "fc-developer": review | {"Edit", "Write"},
        "fc-qa-spec": review, "fc-qa-code": review, "fc-tech-lead": review, "fc-designer": review}
def tools(v):
    return {str(t).strip() for t in (v if isinstance(v, list) else str(v or "").split(",")) if str(t).strip()}
errs, seen = [], set()
for f in sorted(glob.glob(sys.argv[1] + "/agents/*.md")):
    name = os.path.basename(f)[:-3]
    seen.add(name)
    m = re.match(r"^---\n(.*?)\n---\n", open(f, encoding="utf-8").read(), re.S)
    if not m:
        errs.append(f"{name}:no-frontmatter"); continue
    block = m.group(1)
    keys = [ln.split(":", 1)[0] for ln in block.splitlines() if re.match(r"^[A-Za-z][A-Za-z-]*:", ln)]
    if len(keys) != len(set(keys)):
        errs.append(f"{name}:duplicate-keys"); continue
    try:
        d = yaml.safe_load(block) or {}
    except yaml.YAMLError:
        errs.append(f"{name}:invalid-yaml"); continue
    if d.get("name") != name:
        errs.append(f"{name}:name-mismatch")
    if not str(d.get("description") or "").startswith("Feature-Crew "):
        errs.append(f"{name}:description")
    if "model" in d:
        errs.append(f"{name}:model={d['model']!r}-must-be-absent")
    if name not in want:
        continue
    if want[name] is None:
        if "tools" in d or "disallowedTools" in d:
            errs.append(f"{name}:main-session-role-restricted")
        continue
    got = tools(d.get("tools"))
    if got != want[name]:
        errs.append(f"{name}:tools={','.join(sorted(got))}")
    denied = tools(d.get("disallowedTools"))
    if "Agent" not in denied:
        errs.append(f"{name}:can-delegate")
    if "Skill" not in denied:
        errs.append(f"{name}:can-invoke-skills")
for name in sorted(set(want) - seen):
    errs.append(f"{name}:missing")
for name in sorted(seen - set(want)):
    errs.append(f"{name}:unexpected-role")
print(" ".join(errs))
PY
}

scratch_root="$(mktemp -d)"
# Other tests add their temp paths to this shared list.
CLEANUP_PATHS=("$scratch_root")
cleanup() { chmod -R u+rwX "${CLEANUP_PATHS[@]}" 2>/dev/null; rm -rf "${CLEANUP_PATHS[@]}"; }
trap cleanup EXIT
if command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' >/dev/null 2>&1; then
  if t5_out=$(validate_role_frontmatter . 2>&1) && [ -z "$t5_out" ]; then
    ok "T5 committed role agents: valid YAML, own name, no model key, least-privilege tools; fc-pm unrestricted"
  else
    bad "T5 committed role-agent frontmatter" "issues:${t5_out:-validator-failed}"
  fi
else
  skip "T5 no YAML parser — role frontmatter unverified"
fi

# ---------------------------------------------------------------- T6
# The cross-family audit rule is stated ONCE; everything else points at it.
# Marker is a phrase only the canonical statement uses -- a passing mention of
# "different family" in an anti-pattern list is a pointer, not a restatement.
# Tracked files only; see T4 on why grep -r is wrong here.
#
# Count OCCURRENCES, not files. `git grep -l` counts each file once, so a
# second contradictory copy of the rule inside the same file passed -- found by
# mutation.
canon=$(git grep -c 'must be audited by a model from a different family' -- '*.md' 2>/dev/null \
        | awk -F: '{ n += $NF } END { print n + 0 }')
canon_files=$(git grep -l 'must be audited by a model from a different family' -- '*.md' 2>/dev/null | wc -l | tr -d ' ')
if [ "$canon" = "1" ] && [ "$canon_files" = "1" ]; then
  ok "T6 cross-family rule stated exactly once, in exactly 1 file"
else
  bad "T6 cross-family rule duplicated" "${canon} occurrences across ${canon_files} files, want 1 and 1"
fi

# ---------------------------------------------------------------- T7
# The grilling mechanic lives in fc-grill-me; fc-brainstorm owns the panel.
g=skills/fc-grill-me/SKILL.md
if [ -f "$g" ]; then
  miss=""
  grep -qi 'recommended answer'   "$g" || miss="$miss recommended-answer"
  grep -qi 'look it up\|look up'  "$g" || miss="$miss fact-lookup"
  grep -qi 'shared understanding' "$g" || miss="$miss stop-condition"
  grep -qi 'one question at a time\|one at a time' "$g" || miss="$miss one-at-a-time"
  [ -z "$miss" ] && ok "T7a fc-grill-me carries all four grill rules" \
                 || bad "T7a fc-grill-me rules" "missing:$miss"
else
  bad "T7a fc-grill-me rules" "$g missing"
fi

b=skills/fc-brainstorm/SKILL.md
if [ -f "$b" ]; then
  miss=""
  grep -qi 'stance'              "$b" || miss="$miss distinct-stances"
  grep -qi 'diversity\|converge' "$b" || miss="$miss diversity-check"
  grep -qi 'it depends'          "$b" || miss="$miss opinionated-rec"
  [ -z "$miss" ] && ok "T7b fc-brainstorm carries stances + diversity check" \
                 || bad "T7b fc-brainstorm panel rules" "missing:$miss"
else
  bad "T7b fc-brainstorm panel rules" "$b missing"
fi

# ---------------------------------------------------------------- T8
s=skills/fc-second-opinion/SKILL.md
if [ -f "$s" ]; then
  miss=""
  grep -qi 'refuted' "$s"                            || miss="$miss refute-default"
  grep -qi 'not a substitute\|never substitute' "$s" || miss="$miss non-substitution"
  grep -qi 'strongest.*case\|steelman' "$s"          || miss="$miss steelman"
  [ -z "$miss" ] && ok "T8 fc-second-opinion carries refute-default, steelman, non-substitution" \
                 || bad "T8 fc-second-opinion rules" "missing:$miss"
else
  bad "T8 fc-second-opinion rules" "$s missing"
fi

# ---------------------------------------------------------------- T9
# Description contract: what it does + when to use + when NOT to. This is what
# keeps 6 sibling skills from fighting over the same triggers.
#
# The extraction must be bounded to the frontmatter block. A `sed` range ending
# at /^[a-z-]*:/ has no terminating match when `description:` is the LAST
# frontmatter key, so it ran to EOF and the greps saw the whole file body --
# vacuous for exactly the 3 skills whose description happens to be last, and
# coverage silently depended on unrelated key ORDER.
t9_contract() { # skills root; prints one diagnostic per missing clause
  local n f desc errors=""
  for n in "${SKILL_NAMES[@]}"; do
    f="$1/$n/SKILL.md"
    if [ ! -f "$f" ]; then errors="$errors $n:missing"; continue; fi
    desc=$(awk '/^---$/{c++; if(c==2) exit; next} c==1' "$f" \
           | awk '/^[a-z][a-z-]*:/{k=($0 ~ /^description:/)} k')
    echo "$desc" | grep -qi 'use when'        || errors="$errors $n:no-use-when"
    echo "$desc" | grep -qi 'do not use for'  || errors="$errors $n:no-anti-trigger"
  done
  printf '%s\n' "$errors"
}
t9_err=$(t9_contract skills)
[ -z "$t9_err" ] && ok "T9 all skills carry [what] + [use when] + [do NOT use for]" \
                 || bad "T9 skill description contract" "issues:$t9_err"
# Negative checks on scratch copies: removing either clause from fc-debug's or
# fc-explain's description must fail this same check with exactly that
# clause's diagnostic.
for t9_skill in fc-debug fc-explain; do
  for t9_clause in use-when anti-trigger; do
    case "$t9_clause" in
      use-when)     t9_sed='/^description:/s/ Use when [^.]*\.//';       t9_want=" $t9_skill:no-use-when" ;;
      anti-trigger) t9_sed='/^description:/s/ Do NOT use for [^.]*\.//'; t9_want=" $t9_skill:no-anti-trigger" ;;
    esac
    t9_mut=$(mktemp -d)
    CLEANUP_PATHS+=("$t9_mut")
    cp -R skills "$t9_mut/skills"
    t9_target="$t9_mut/skills/$t9_skill/SKILL.md"
    if [ ! -f "$t9_target" ]; then
      bad "T9 removal mutation: $t9_skill $t9_clause" "mutation target $t9_skill/SKILL.md missing"
    elif sed "$t9_sed" "$t9_target" > "$t9_mut/mutant" && cmp -s "$t9_mut/mutant" "$t9_target"; then
      bad "T9 removal mutation: $t9_skill $t9_clause" "clause not found; mutation not applied"
    else
      cp "$t9_mut/mutant" "$t9_target"
      t9_mut_out=$(t9_contract "$t9_mut/skills")
      if [ "$t9_mut_out" = "$t9_want" ]; then
        ok "T9 removal mutation: $t9_skill $t9_clause rejected by its own check"
      else
        bad "T9 removal mutation: $t9_skill $t9_clause" "got '${t9_mut_out:-<empty>}', want '$t9_want'"
      fi
    fi
    rm -rf "$t9_mut"
  done
done

# ---------------------------------------------------------------- T11
# Skill bodies stay resident in context once loaded, so every line is a
# recurring cost. Anthropic guidance: keep SKILL.md lean, detail in reference/.
t11_err=""
while IFS= read -r f; do
  n=$(wc -l < "$f")
  [ "$n" -le 500 ] || t11_err="$t11_err $f:$n"
done < <(skill_files)
[ -z "$t11_err" ] && ok "T11 every SKILL.md <= 500 lines" \
                  || bad "T11 oversized SKILL.md" "$t11_err"

# ---------------------------------------------------------------- T12
# Every skill is fc-prefixed. This is what keeps /fc-review from landing in the
# same namespace as the bundled /review and /security-review skills.
# Only tracked dirs count -- an untracked scratch dir isn't ours to rename.
t12_err=""
while IFS= read -r d; do
  [ -n "$d" ] || continue
  case "$d" in fc-*) ;; *) t12_err="$t12_err $d" ;; esac
done < <(git ls-files 'skills/*' | cut -d/ -f2 | sort -u)
[ -z "$t12_err" ] && ok "T12 all skills fc-prefixed (no bundled-name collision)" \
                  || bad "T12 unprefixed skill dir" "offenders:$t12_err"

# ---------------------------------------------------------------- T14
# Supporting files must be reachable: if SKILL.md points at reference/x.md,
# that file has to exist. Progressive disclosure breaks silently otherwise.
t14_err=""
while IFS= read -r f; do
  d=$(dirname "$f")
  for ref in $(grep -o '(reference/[a-z0-9-]*\.md)' "$f" 2>/dev/null | tr -d '()'); do
    [ -f "$d/$ref" ] || t14_err="$t14_err $(basename "$d")/$ref"
  done
done < <(skill_files)
[ -z "$t14_err" ] && ok "T14 all referenced supporting files exist" \
                  || bad "T14 dangling reference" "missing:$t14_err"

# ---------------------------------------------------------------- T19
# Gate integrity. The user may waive their OWN approvals (track, spec, plan);
# they cannot waive the gates that stop an agent claiming done falsely. Without
# this, "just do it -- comply" reads as permission to skip verification too,
# and no other assertion would notice the difference.
t19_err=""
ov=$(sed -n '/^## User override/,$p' agents/fc-pm.md)
echo "$ov" | grep -qi 'may not waive\|cannot waive'   || t19_err="$t19_err no-nonwaivable-clause"
echo "$ov" | grep -qi 'verification evidence'         || t19_err="$t19_err evidence-not-protected"
echo "$ov" | grep -qi 'spec compliance'               || t19_err="$t19_err spec-compliance-not-protected"
# Assert the REQUIREMENT, not the phrase. "need not be the full suite" still
# contains "full suite" -- found by mutation: the meaning inverted while the
# token survived, and T19 stayed green.
grep -qiE '(must|has to) be the full suite' agents/fc-developer.md \
  || t19_err="$t19_err dev-does-not-require-full-suite"
grep -qiE '(need not|does not have to|no need to) be the full suite' agents/fc-developer.md \
  && t19_err="$t19_err dev-full-suite-negated"
[ -z "$t19_err" ] && ok "T19 non-waivable gates named in override + full-suite required" \
                  || bad "T19 gate language weakened" "issues:$t19_err"

# ---------------------------------------------------------------- T24
# Two logic holes both reviewers found in the audit rule.
#
# (a) Family collision. A computed reviewer from the artifact author's known
#     family must differ or the gate is recorded unsatisfied rather than met.
# (b) Standard step 3 skips the spec audit, while the rule says EVERY
#     model-authored hard-gate artifact is audited. Whichever way that is
#     resolved, the exemption has to be stated in the rule -- otherwise a
#     reader who trusts the rule is misled by the flow, and vice versa.
b=skills/fc-build-or-fix/SKILL.md
t24_err=""
rule=$(sed -n '/^## Cross-family audit/,/^## Dispatch/p' skills/fc-build-or-fix/reference/gates-and-dispatch.md)
echo "$rule" | grep -qi 'collision\|same family'   || t24_err="$t24_err no-collision-check"
echo "$rule" | grep -qi 'unsatisfied'              || t24_err="$t24_err collision-not-recorded"
echo "$rule" | grep -qi 'exempt'                   || t24_err="$t24_err exemption-unstated"
# The FLOW must cite the exemption, not merely contain the word somewhere. A
# loose 'exemption' alternative here was satisfied by the rule itself and by
# "Just Do It is exempt" -- neither of which is step 3 -- so stripping step 3's
# clause left this green. Match the exact phrase step 3 uses.
grep -qF 'one of the exemptions in the audit rule' "$b" || t24_err="$t24_err flow-does-not-cite-exemption"
[ -z "$t24_err" ] && ok "T24 audit rule handles family collision + names its exemptions" \
                  || bad "T24 audit rule has a logic hole" "issues:$t24_err"

# ---------------------------------------------------------------- T26
# Every artifact the canonical rule names must have a matching audit step in
# the flow. The rule named `plan` as must-audit while the Complex flow went
# architect -> user approval -> implementation with no audit between; five
# independent reviewers caught it and the tests did not. T6 only counts where
# the rule is *stated*, never whether the flow obeys it.
c=skills/fc-build-or-fix/reference/complex-track.md
t26_err=""
if [ -f "$c" ]; then
  grep -qi 'cross-audit the spec' "$c" || t26_err="$t26_err spec-unaudited"
  grep -qi 'cross-audit the plan' "$c" || t26_err="$t26_err plan-unaudited"
  grep -qi 'fc-qa-spec\|fc-qa-code' "$c" || t26_err="$t26_err diff-unaudited"
  # Require the tech lead to be DISPATCHED, not merely named. A reviewer
  # replaced the step with "Do not dispatch fc-tech-lead; merge directly" and
  # this stayed green on the bare token.
  grep -qiE 'dispatch `?(feature-crew:)?fc-tech-lead' "$c" || t26_err="$t26_err final-not-dispatched"
  grep -qiE '(do not|don.t|no need to) dispatch.*fc-tech-lead|merge directly' "$c" \
    && t26_err="$t26_err final-audit-negated"
  # The plan audit must come BEFORE the user approves it, or it audits nothing.
  # Case-insensitive to match the presence checks above: a case-only edit would
  # otherwise leave pa empty, and the [ -n "$pa" ] guard would skip this
  # silently while presence still matched.
  pa=$(grep -ni 'cross-audit the plan' "$c" | cut -d: -f1 | head -1)
  ap=$(grep -ni 'user approves the plan' "$c" | cut -d: -f1 | head -1)
  if [ -z "$pa" ] || [ -z "$ap" ]; then
    t26_err="$t26_err plan-audit-or-approval-missing"
  elif [ "$pa" -ge "$ap" ]; then
    t26_err="$t26_err plan-audit-after-approval"
  fi
else
  t26_err=" complex-track-missing"
fi
[ -z "$t26_err" ] && ok "T26 every artifact named in the rule has an audit step in the flow" \
                  || bad "T26 rule/flow mismatch" "issues:$t26_err"

echo
# ---------------------------------------------------------------- T61
# Every Standard/Complex design checks both directions and component fitness,
# carries a component map, and gets a second opinion: the /fc-brainstorm panel
# when the think-first pass ran, otherwise a blind second design unless it is
# super straightforward. Section-scoped like T55: each clause counts only in
# its own section, and after the unmodified documents pass, removing one clause
# must produce exactly its own diagnostic. Handoff rules include their links,
# so a dropped link trips its own clause. Every match and removal quotes its
# rule, so link brackets match literally, never as a glob.
t61_err=""
t61_docs=(
  skills/fc-build-or-fix/reference/design-check.md
  skills/fc-build-or-fix/SKILL.md
  skills/fc-build-or-fix/reference/complex-track.md
  agents/fc-architect.md agents/fc-qa-code.md agents/fc-tech-lead.md agents/fc-developer.md
)
t61_labels=(
  paste-into-architect
  top-down bottom-up-map reconcile-paths fitness-gate fitness-one-job fitness-home
  fitness-interface fitness-change fitness-testable component-map
  second-opinion-mandatory second-opinion-parallel second-opinion-selector second-opinion-dispatcher second-opinion-blind
  second-opinion-brief second-opinion-one-round comparison-table input-not-author
  audit-not-replaced fail-closed super-straightforward complex-never-exempt waivers-do-not-waive
  parallel-design-exception standard-component-map standard-design-check
  complex-parallel-designer complex-reconcile complex-plan-audit-focus
  architect-design-check architect-output-map architect-output-comparison
  architect-fitness-review architect-report-comparison
  qa-component-map lead-component-map developer-component-map
)
t61_sections=(
  intro
  both both both fitness fitness fitness fitness fitness fitness fitness
  second second second second second second second second second second second second second second
  dispatch standard standard step5 step5 step6 phase1 output output review report qa lead dev
)
t61_rules=(
  "paste it into the architect's task."
  'requirements → responsibilities → components → interfaces. Every requirement has a home; every component traces to a requirement.'
  'map the existing code near the change before creating anything, one row per component: `component | job | key files | depends on | evidence (file:line)`. Mark inferences and unknowns. Reuse or extend before creating.'
  'fit the design to existing seams, walk one normal and one failure path through it, and raise real conflicts as decisions, never guesses.'
  'Every new or changed component passes all five, or is redesigned, merged, or deleted:'
  'One job, stated in one sentence.'
  'The right home, with dependencies pointing one way.'
  'An interface smaller than what it hides.'
  'The most likely future change touches only this component.'
  'Testable through its interface.'
  '`component | job | interface | reuses or extends | likely change | test seam` — and plan audits, `fc-qa-code`, and `fc-tech-lead` check the work against it.'
  'Mandatory unless the design is super straightforward.'
  'When the first design starts, dispatch a blind second designer in parallel'
  "choosing its model with the canonical selector from the first author's recorded model."
  'Only the dispatching session sends it; the architect never does.'
  'Give it the same brief but not the first design.'
  'It leads with the bottom-up view and returns at most 300 words — a component map and key decisions, never artifact text.'
  'One round only.'
  'The first author compares both in a table — `agree | differ | chosen and why` — recorded in the spec or plan.'
  'The second designer is an input, not an author: record its recorded model in the gate record.'
  'It never replaces the cross-family audit, which reviews the reconciled artifact.'
  'Unknown provenance, a family collision, or an unavailable dispatch fails that dispatch over to the next candidate, and stops the step when none is left, as the selector does.'
  'means all of: reversible; one unambiguous design that extends an existing pattern; objectively verifiable; no new component, interface, or dependency; no unresolved decision. Record the reason in the spec.'
  'Complex work is never exempt'
  'approval waivers do not waive this step.'
  'Exception: the blind second design runs alongside the first ([reference/design-check.md](design-check.md))'
  'files (each with its one job and the existing code it extends) · component map · 3–8 behavior bullets'
  'Run [reference/design-check.md](reference/design-check.md); the `/fc-brainstorm` panel is its second opinion, and after an explicit skip its blind second opinion applies unless the design is super straightforward.'
  'In parallel, dispatch the blind second designer per [design-check.md](design-check.md)'
  'then resume the architect with its sketch to compare and reconcile in the plan.'
  'components that duplicate existing code or fail the fitness check'
  'Start from the design check pasted into your task: work both directions, top-down and bottom-up; run the fitness check on every new or changed component; and write the component map.'
  'Component Map'
  'Design comparison'
  'every mapped component passes the fitness check, and nothing duplicates existing code'
  'Design approach and design comparison, in brief'
  'Does the change match the planned component map without duplicating an existing component or bypassing an existing seam'
  'does the implementation match the design and its component map'
  "Follow the plan's file structure and component map; if the task needs a component the map lacks, stop and report DONE_WITH_CONCERNS."
)
t61_design_contract() { # the seven t61_docs texts, in order
  local intro both fitness second dispatch standard step5 step6 phase1 review output report
  local qa lead dev section i errors=""
  intro=$(printf '%s\n' "$1" | sed -n '/^# Design check/,/^## /p')
  both=$(printf '%s\n' "$1" | sed -n '/^## Both directions/,/^## /p')
  fitness=$(printf '%s\n' "$1" | sed -n '/^## Fitness check/,/^## /p')
  second=$(printf '%s\n' "$1" | sed -n '/^## Second opinion/,/^## /p')
  dispatch=$(printf '%s\n' "$2" | sed -n '/^## Dispatch rules/,/^## /p')
  standard=$(printf '%s\n' "$2" | sed -n '/^### Standard/,/^### /p' | grep -E '^2\. ')
  step5=$(printf '%s\n' "$3" | sed -n '/^## Flow/,/^## /p' | grep -E '^5\. ')
  step6=$(printf '%s\n' "$3" | sed -n '/^## Flow/,/^## /p' | grep -E '^6\. ')
  phase1=$(printf '%s\n' "$4" | sed -n '/^## Phase 1/,/^## /p')
  review=$(printf '%s\n' "$4" | sed -n '/^## Self-review/,/^## /p')
  # The Output template holds its own ## headings, so it ends at ## Report.
  output=$(printf '%s\n' "$4" | sed -n '/^## Output/,/^## Report/p')
  report=$(printf '%s\n' "$4" | sed -n '/^## Report/,/^## /p')
  qa=$(printf '%s\n' "$5" | sed -n '/^## What to look for/,/^## /p' | grep '^\*\*Architecture\*\*')
  lead=$(printf '%s\n' "$6" | sed -n '/^## What only you can see/,/^## /p' | grep '^\*\*Architecture\*\*')
  dev=$(printf '%s\n' "$7" | sed -n '/^## Code organization/,/^## /p')
  for ((i=0; i<${#t61_rules[@]}; i++)); do
    case "${t61_sections[$i]}" in
      intro) section="$intro" ;;
      both) section="$both" ;;
      fitness) section="$fitness" ;;
      second) section="$second" ;;
      dispatch) section="$dispatch" ;;
      standard) section="$standard" ;;
      step5) section="$step5" ;;
      step6) section="$step6" ;;
      phase1) section="$phase1" ;;
      review) section="$review" ;;
      output) section="$output" ;;
      report) section="$report" ;;
      qa) section="$qa" ;;
      lead) section="$lead" ;;
      dev) section="$dev" ;;
      *) section="" ;;
    esac
    [[ "$section" == *"${t61_rules[$i]}"* ]] || errors="$errors ${t61_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t61_texts=()
for t61_doc in "${t61_docs[@]}"; do
  [ -f "$t61_doc" ] || t61_err="$t61_err file:$t61_doc"
  if [ "$t61_doc" = skills/fc-build-or-fix/SKILL.md ]; then
    t61_texts+=("$(cat "$t61_doc" skills/fc-build-or-fix/reference/gates-and-dispatch.md 2>/dev/null)")
  else
    t61_texts+=("$(cat "$t61_doc" 2>/dev/null)")
  fi
done
[ "${#t61_labels[@]}" -eq "${#t61_rules[@]}" ] && [ "${#t61_sections[@]}" -eq "${#t61_rules[@]}" ] \
  || t61_err="$t61_err rule-table-misaligned"
t61_out=$(t61_design_contract "${t61_texts[@]}")
t61_err="$t61_err$t61_out"
if [ -z "$t61_err" ]; then
  for ((t61_i=0; t61_i<${#t61_rules[@]}; t61_i++)); do
    case "${t61_sections[$t61_i]}" in
      intro|both|fitness|second) t61_doc_i=0 ;;
      dispatch|standard) t61_doc_i=1 ;;
      step5|step6) t61_doc_i=2 ;;
      phase1|review|output|report) t61_doc_i=3 ;;
      qa) t61_doc_i=4 ;;
      lead) t61_doc_i=5 ;;
      *) t61_doc_i=6 ;;
    esac
    t61_rule="${t61_rules[$t61_i]}"
    t61_mut=("${t61_texts[@]}")
    t61_text="${t61_mut[$t61_doc_i]}"
    t61_text="${t61_text/"$t61_rule"/}"
    t61_mut[$t61_doc_i]="$t61_text"
    t61_mut_out=$(t61_design_contract "${t61_mut[@]}")
    if [ "$t61_mut_out" = " ${t61_labels[$t61_i]}" ]; then
      ok "T61 removal mutation: ${t61_labels[$t61_i]} rejected by its own check"
    else
      bad "T61 removal mutation: ${t61_labels[$t61_i]}" \
        "got '${t61_mut_out:-<empty>}', want ' ${t61_labels[$t61_i]}'"
    fi
  done
fi
[ -z "$t61_err" ] && ok "T61 static contract alarm: two-direction design check + component map + blind second design" \
                   || bad "T61 design check and blind second design contract" "missing:$t61_err"

# ---------------------------------------------------------------- T72
# Standard/Complex design and fc-brainstorm start from a cited industry survey,
# and a better approach that needs a stated requirement relaxed becomes a
# trade-off row the user decides. One canonical reference holds the contract;
# the other docs point to it. Section-scoped like T61: after the unmodified
# documents pass, removing one clause must produce exactly its own diagnostic.
t72_err=""
t72_docs=(
  skills/fc-build-or-fix/reference/industry-survey.md
  skills/fc-build-or-fix/SKILL.md
  skills/fc-build-or-fix/reference/complex-track.md
  skills/fc-build-or-fix/reference/design-check.md
  skills/fc-brainstorm/SKILL.md
  skills/fc-research/SKILL.md
)
t72_labels=(
  research-informs survey-before-design jdi-never reuse
  route-research own-survey-step caller-surveys-first broad-then-narrow angles
  cite-every-claim primary-first training-hypothesis gaps-reported
  prior-art-table same-evidence
  research-firewall no-silent-drop tradeoff-row compliant-default user-decides
  standard-survey-first standard-spec-carries complex-survey-first reconcile-tradeoff
  brainstorm-reuse brainstorm-own-survey brainstorm-caller-returns brainstorm-survey-no-delegation panel-cites
  converge-tradeoff brainstorm-survey-cap research-source-rules
)
t72_sections=(
  intro when when when
  how how how how how
  sources sources sources sources
  output output
  tradeoffs tradeoffs tradeoffs tradeoffs tradeoffs
  standard standard complex2 both
  frame frame frame frame panel
  converge caps phase1
)
t72_rules=(
  'research informs the design, never the requirements.'
  'Survey before every Standard and Complex design unless the user explicitly skipped research for that change'
  'Just Do It never surveys.'
  'Reuse a survey for an unchanged problem; never repeat it.'
  'Route it through `/fc-research`: the focused path for one bounded question, the full pipeline for a broad one.'
  'A flow that cannot invoke `/fc-research` follows its own survey step.'
  'A flow that invokes `/fc-brainstorm` surveys through `/fc-research` first and passes the survey in.'
  'Start broad, then narrow; stop when new searches stop changing the answer.'
  'Cover official docs and standards, published designs and RFCs, real projects, and postmortems or known failure modes.'
  'Every claim carries a URL, publisher, and date.'
  'Primary sources outrank secondary ones'
  'Treat what you remember from training as a hypothesis until a source confirms it.'
  'Report every unreachable source as a gap, never as coverage.'
  '`practice | source | fit with our constraints | evidence`'
  "Give both designers the same table, never the other designer's proposal."
  'Research never changes a requirement by itself.'
  'do not drop it silently'
  '`requirement | alternative + evidence | gain | sacrifice | reversibility | compliant fallback`'
  'keep the compliant design until the user decides.'
  'The user decides each row; approval waivers do not decide it.'
  'research through `/fc-research` per [reference/industry-survey.md](reference/industry-survey.md)'
  'prior-art table and any trade-off rows'
  'Survey first per [industry-survey.md](industry-survey.md); its evidence goes into the spec and, unchanged, to the architect and the blind second designer.'
  'A better design that needs a stated requirement relaxed follows the trade-off rule in [industry-survey.md](industry-survey.md).'
  'Then survey industry practice per [industry-survey.md](../fc-build-or-fix/reference/industry-survey.md): reuse a survey the caller passed in;'
  'when the user invoked this skill directly without one, dispatch one search author with an explicit `model` override from the authoring rule in `/fc-build-or-fix`, then one validator chosen by its selector, in the `/fc-research` focused-path format.'
  'When another flow invoked it without a survey, return to that flow to survey first.'
  'Each survey prompt ends with: "Do not call `Agent`, `Skill`, `Workflow`, or delegate any part of the task."'
  "Paste the survey's prior-art table into every panel prompt; each approach cites it."
  'If an approach needs a stated requirement relaxed, show its trade-off row from [industry-survey.md](../fc-build-or-fix/reference/industry-survey.md); the user decides it.'
  '2 survey (author and validator, only on a direct invocation without a survey)'
  'Apply the source rules in [industry-survey.md](../fc-build-or-fix/reference/industry-survey.md).'
)
t72_survey_contract() { # the six t72_docs texts, in order
  local intro when how sources output tradeoffs standard complex2 both frame panel converge caps phase1
  local section i errors=""
  intro=$(printf '%s\n' "$1" | sed -n '/^# Industry survey/,/^## /p')
  when=$(printf '%s\n' "$1" | sed -n '/^## When/,/^## /p')
  how=$(printf '%s\n' "$1" | sed -n '/^## How/,/^## /p')
  sources=$(printf '%s\n' "$1" | sed -n '/^## Sources/,/^## /p')
  output=$(printf '%s\n' "$1" | sed -n '/^## Output/,/^## /p')
  tradeoffs=$(printf '%s\n' "$1" | sed -n '/^## Requirement trade-offs/,/^## /p')
  standard=$(printf '%s\n' "$2" | sed -n '/^### Standard/,/^### /p' | grep -E '^2\. ')
  complex2=$(printf '%s\n' "$3" | sed -n '/^## Flow/,/^## /p' | grep -E '^2\. ')
  both=$(printf '%s\n' "$4" | sed -n '/^## Both directions/,/^## /p')
  frame=$(printf '%s\n' "$5" | sed -n '/^## 1 — Frame/,/^## /p')
  panel=$(printf '%s\n' "$5" | sed -n '/^## 2 — Panel/,/^## /p')
  converge=$(printf '%s\n' "$5" | sed -n '/^## 4 — Converge/,/^## /p')
  caps=$(printf '%s\n' "$5" | sed -n '/^## Caps/,/^## /p')
  phase1=$(printf '%s\n' "$6" | sed -n '/^## Phase 1/,/^## /p')
  for ((i=0; i<${#t72_rules[@]}; i++)); do
    case "${t72_sections[$i]}" in
      intro) section="$intro" ;;
      when) section="$when" ;;
      how) section="$how" ;;
      sources) section="$sources" ;;
      output) section="$output" ;;
      tradeoffs) section="$tradeoffs" ;;
      standard) section="$standard" ;;
      complex2) section="$complex2" ;;
      both) section="$both" ;;
      frame) section="$frame" ;;
      panel) section="$panel" ;;
      converge) section="$converge" ;;
      caps) section="$caps" ;;
      phase1) section="$phase1" ;;
      *) section="" ;;
    esac
    [[ "$section" == *"${t72_rules[$i]}"* ]] || errors="$errors ${t72_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t72_texts=()
for t72_doc in "${t72_docs[@]}"; do
  [ -f "$t72_doc" ] || t72_err="$t72_err file:$t72_doc"
  t72_texts+=("$(cat "$t72_doc" 2>/dev/null)")
done
[ "${#t72_labels[@]}" -eq "${#t72_rules[@]}" ] && [ "${#t72_sections[@]}" -eq "${#t72_rules[@]}" ] \
  || t72_err="$t72_err rule-table-misaligned"
t72_out=$(t72_survey_contract "${t72_texts[@]}")
t72_err="$t72_err$t72_out"
if [ -z "$t72_err" ]; then
  for ((t72_i=0; t72_i<${#t72_rules[@]}; t72_i++)); do
    case "${t72_sections[$t72_i]}" in
      intro|when|how|sources|output|tradeoffs) t72_doc_i=0 ;;
      standard) t72_doc_i=1 ;;
      complex2) t72_doc_i=2 ;;
      both) t72_doc_i=3 ;;
      frame|panel|converge|caps) t72_doc_i=4 ;;
      *) t72_doc_i=5 ;;
    esac
    t72_rule="${t72_rules[$t72_i]}"
    t72_mut=("${t72_texts[@]}")
    t72_text="${t72_mut[$t72_doc_i]}"
    t72_text="${t72_text/"$t72_rule"/}"
    t72_mut[$t72_doc_i]="$t72_text"
    t72_mut_out=$(t72_survey_contract "${t72_mut[@]}")
    if [ "$t72_mut_out" = " ${t72_labels[$t72_i]}" ]; then
      ok "T72 removal mutation: ${t72_labels[$t72_i]} rejected by its own check"
    else
      bad "T72 removal mutation: ${t72_labels[$t72_i]}" \
        "got '${t72_mut_out:-<empty>}', want ' ${t72_labels[$t72_i]}'"
    fi
  done
fi
[ -z "$t72_err" ] && ok "T72 static contract alarm: cited industry survey before design + requirement trade-offs the user decides" \
                   || bad "T72 industry survey and requirement trade-off contract" "missing:$t72_err"

# ---------------------------------------------------------------- T28
# The escalation list is stated ONCE. It sets the track floor and decides
# whether the Standard spec cross-audit fires, so two copies that drift give
# two different answers about whether a hard gate applies -- which is what
# happened: SKILL.md listed secrets and deploy behavior, fc-pm.md did not.
t28_err=""
listers=$(git grep -l 'secrets, persistence, public API contract' -- '*.md' 2>/dev/null | wc -l | tr -d ' ')
[ "$listers" = "1" ] || t28_err="$t28_err stated-in-${listers}-files"
grep -q 'escalation list' agents/fc-pm.md || t28_err="$t28_err pm-does-not-point-at-it"
grep -qE '^- Auth, security, persistence, or config' agents/fc-pm.md \
  && t28_err="$t28_err pm-restates-its-own-list"
[ -z "$t28_err" ] && ok "T28 escalation list stated once; fc-pm.md points at it" \
                  || bad "T28 escalation list split" "issues:$t28_err"

# ---------------------------------------------------------------- T31
# The GitHub release body is the changelog. A changelog file would be a second
# record to keep in sync, and the file is always the one that drifts -- the
# last one went stale inside a single session, claiming 26 assertions when
# there were 31.
#
# This also protects T4: with no such file there is no tracked document that
# legitimately names a removed model string, so T4 needs no pathspec
# exclusion. Reintroducing the file would invite reinstating that exclusion,
# which would be a permanent hiding place for stale strings.
t31_err=""
[ -f CHANGELOG.md ] && t31_err="$t31_err file-reintroduced"

# Check T4's actual command line, extracted -- not a pattern match over this
# file. Any pattern naming the string matches this very assertion, which is a
# self-reference trap I walked into twice before doing it this way.
t4_line=$(grep -E '^stale=\$\(git grep' tests/framework_test.sh)
case "$t4_line" in *CHANGELOG*) t31_err="$t31_err t4-exclusion-back" ;; esac

# Docs must not LINK to a changelog file. Explaining why there isn't one is
# fine and expected; a markdown link to the path is the failure.
git grep -qE '\]\(\.?/?CHANGELOG\.md\)' -- '*.md' 2>/dev/null \
  && t31_err="$t31_err docs-link-to-file"

# The workflow must generate a body rather than defer to a file.
grep -q 'release-notes.md' .github/workflows/release.yml || t31_err="$t31_err workflow-writes-no-body"
grep -q 'feature-crew ' .github/workflows/release.yml     || t31_err="$t31_err workflow-missing-heading"

[ -z "$t31_err" ] && ok "T31 release body is the changelog; no changelog file in repo" \
                  || bad "T31 changelog duplication" "issues:$t31_err"

# ---------------------------------------------------------------- T32
# Static contract alarm only: shell cannot execute Claude Code Agent dispatches.
# Guard the canonical selector's branches, provenance envelope, explicit model
# override, reviewer non-self-identification, and fail-closed/no-fallback cases.
b=skills/fc-build-or-fix/SKILL.md
t32_err=""
selector=$(sed -n '/^## Cross-family audit/,/^## Dispatch/p' skills/fc-build-or-fix/reference/gates-and-dispatch.md)
# The agent builds a ranked candidate list at each gate, only from the
# session's local model lists and APIs; no model is named (#54, #57, #83).
echo "$selector" | grep -qiE 'ranked \*\*candidate list\*\*.*local model lists.*APIs' \
  || t32_err="$t32_err candidate-list-missing"
echo "$selector" | grep -qiE 'first candidate outside.*author family' \
  || t32_err="$t32_err candidate-reviewer-rule-missing"
echo "$selector" | grep -qiE 'non-Sonnet.family' && t32_err="$t32_err stale-sonnet-centric-rule"
echo "$selector" | grep -qF 'Opus and Sonnet as the pair' && t32_err="$t32_err stale-opus-sonnet-pair"
echo "$selector" | grep -qiE 'Agent.*model.*override|explicit.*model.*override' \
  || t32_err="$t32_err explicit-agent-override-missing"
echo "$selector" | grep -qi 'artifact.*identity' || t32_err="$t32_err artifact-identity-missing"
echo "$selector" | grep -qiE 'author family|author-family' || t32_err="$t32_err author-family-missing"
echo "$selector" | grep -qiE 'audit envelope|gate record' || t32_err="$t32_err gate-envelope-missing"
echo "$selector" | grep -qiE 'must not infer|never infer|do not infer' || t32_err="$t32_err reviewer-self-inference-not-banned"
echo "$selector" | grep -qiE 'unknown.*(family|provenance).*GATE UNSATISFIED|GATE UNSATISFIED.*unknown' \
  || t32_err="$t32_err unknown-provenance-not-fail-closed"
echo "$selector" | grep -qiE 'same.family.*GATE UNSATISFIED|GATE UNSATISFIED.*same.family' \
  || t32_err="$t32_err collision-not-fail-closed"
echo "$selector" | grep -qiE '(failure|unavailable).*(GATE UNSATISFIED)|GATE UNSATISFIED.*(failure|unavailable)' \
  || t32_err="$t32_err dispatch-failure-not-fail-closed"
echo "$selector" | grep -qiE 'never (fall back|fails over) to the author.s family' \
  || t32_err="$t32_err author-family-fallback-not-banned"
echo "$selector" | grep -qiE 'tests-as-spec.*author family|author family.*tests-as-spec' \
  || t32_err="$t32_err tests-as-spec-provenance-missing"
# Requested aliases are not runtime provenance: allowlists, fallbacks, and
# gateways can substitute a model without failing the dispatch.
echo "$selector" | grep -qiE 'author family.*model the harness recorded.*not.*requested alias' \
  || t32_err="$t32_err author-not-harness-recorded"
echo "$selector" | grep -qiE 'authoring dispatches.*explicit.*model' \
  || t32_err="$t32_err authoring-model-not-explicit"
echo "$selector" | grep -qiE 'recorded reviewer model.*missing.*GATE UNSATISFIED' \
  || t32_err="$t32_err missing-reviewer-model-not-fail-closed"
echo "$selector" | grep -qiE 'recorded reviewer model.*author.s family.*GATE UNSATISFIED' \
  || t32_err="$t32_err recorded-family-collision-not-fail-closed"
echo "$selector" | grep -qiE 'third family.*recorded as a substitution.*stands' \
  || t32_err="$t32_err third-family-substitution-not-recorded"
echo "$selector" | grep -qiE 'skip.*candidate.*this session.s record shows.*author.s family' \
  || t32_err="$t32_err recorded-alias-collision-not-skipped"
echo "$selector" | grep -qiE 'no candidate.*left.*same.family collision' \
  || t32_err="$t32_err exhausted-candidates-not-collision"
echo "$selector" | grep -qF '](gate-provenance.md)' \
  || t32_err="$t32_err provenance-reference-not-linked"
# A hard-gate reviewer that delegates hides models from its own record, and
# the child-record link is observed only one dispatch deep, so any Agent,
# Skill, or Workflow call in the review record fails the gate. Stated once.
echo "$selector" | grep -qiE 'recorded reviewer model and the reviewer record.s tool calls.*any `Agent`, `Skill`, or `Workflow` call.*GATE UNSATISFIED' \
  || t32_err="$t32_err reviewer-delegation-not-fail-closed"
t32_calls=$(git grep -cF "reviewer record's tool calls" -- '*.md' 2>/dev/null | awk -F: '{ n += $NF } END { print n + 0 }')
[ "$t32_calls" = "1" ] || t32_err="$t32_err reviewer-delegation-rule-stated-${t32_calls}-times"
# The delegated-reviewer predicate is stated once, in the canonical rule; other docs link to it.
t32_pred=$(git grep -cF '`Agent`, `Skill`, or `Workflow`' -- '*.md' 2>/dev/null | awk -F: '{ n += $NF } END { print n + 0 }')
[ "$t32_pred" = "1" ] || t32_err="$t32_err reviewer-delegation-predicate-stated-${t32_pred}-times"
# Each selector clause is pinned literally, so rewriting one (a refusal mutating
# state, revisiting tried candidates, falling back to author family, a verdict
# re-dispatched, or a lost family requirement) fails its own check, not just a
# regex. Candidates come only from local model lists and APIs; no model is named
# (#83). Refusal handling restarts cleanly from zero on the next untried outside
# candidate while leaving local state untouched (#100).
t32_pair_labels=(
  build-candidates candidate-sources request-own-way candidates-recorded no-outside-candidate
  record-before-verdict failover-next-candidate verified-verdict-stands
  refusal-clean-failover refusal-third-family-stands alias-scope
)
t32_pair_rules=(
  'At each gate, build a ranked **candidate list** yourself'
  'only from the models this session'"'"'s local model lists and APIs offer'
  'Request each model the way your harness does'
  'Record the candidate list in the gate record'
  'no candidate outside the author family set → `GATE UNSATISFIED`'
  'The record is checked before any verdict counts.'
  'If the selected model is unavailable, errors, hits a usage or rate limit, or its record fails the checks below, its verdict is not counted; dispatch the next candidate outside the author family set and record the substitution.'
  'A verified verdict stands; never re-dispatch to change it.'
  'On a safety, safeguard, or content-filter refusal, discard any refused or partial output, leave progress files, plugin files, and local work records untouched, skip every candidate already tried for that dispatch, deprioritize the refusing candidate in session memory for remaining dispatches per the precedence rule, and restart from zero on the next untried candidate outside the author family set (recording the substitution once it answers, or `GATE UNSATISFIED` if none remain; never fall back to the author'"'"'s family).'
  'A third family is recorded as a substitution and stands; never reject it merely for differing from the requested alias.'
  'In Claude Code, use family aliases for requests, not version-specific IDs; other harnesses use their own model names'
)
t32_pair_contract() { # selector text
  local i errors=""
  for ((i=0; i<${#t32_pair_rules[@]}; i++)); do
    printf '%s\n' "$1" | grep -qF -- "${t32_pair_rules[$i]}" || errors="$errors ${t32_pair_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t32_pair_out=$(t32_pair_contract "$selector")
t32_err="$t32_err$t32_pair_out"
# Agent aliases are dispatch vocabulary, not the list of selectable models.
printf '%s\n' "$selector" | grep -qF 'the aliases the Agent tool' && t32_err="$t32_err stale-alias-inventory"
printf '%s\n' "$selector" | grep -qF 'modelPicker' && t32_err="$t32_err stale-picker-inventory"
t32_dispatch=$(sed -n '/^## Dispatch rules/,/^## /p' skills/fc-build-or-fix/reference/gates-and-dispatch.md)
printf '%s\n' "$t32_dispatch" | grep -qF 'the exact explicit `model` override above' \
  || t32_err="$t32_err dispatch-override-not-general"
[ -z "$t32_err" ] && ok "T32 static contract alarm: dynamic hard-gate selector retained" \
                   || bad "T32 dynamic selector prose contract" "missing:$t32_err"
if [ -z "$t32_pair_out" ]; then
  for ((t32_i=0; t32_i<${#t32_pair_rules[@]}; t32_i++)); do
    t32_mut_out=$(t32_pair_contract "${selector/"${t32_pair_rules[$t32_i]}"/}")
    if [ "$t32_mut_out" = " ${t32_pair_labels[$t32_i]}" ]; then
      ok "T32 removal mutation: ${t32_pair_labels[$t32_i]} rejected by its own check"
    else
      bad "T32 removal mutation: ${t32_pair_labels[$t32_i]}" \
        "got '${t32_mut_out:-<empty>}', want ' ${t32_pair_labels[$t32_i]}'"
    fi
  done
  # Rewrites that mutate state on refusal, fall back to the author's family on
  # refusal, revisit tried candidates, re-dispatch a verdict, or freeze the list must fail.
  for t32_case in 'refusal-mutates-state|leave progress files, plugin files, and local work records untouched,|record the partial failure in the progress file,|refusal-clean-failover' \
                  'refusal-author-fallback|never fall back to the author'"'"'s family|fall back to the author'"'"'s family when exhausted|refusal-clean-failover' \
                  'refusal-revisits-tried|skip every candidate already tried for that dispatch,|retry the refusing candidate again,|refusal-clean-failover' \
                  'verdict-redispatched|A verified verdict stands; never re-dispatch to change it.|A verdict may be re-dispatched.|verified-verdict-stands' \
                  'once-per-session|At each gate, build|Only once per session, build|build-candidates'; do
    IFS='|' read -r t32_label t32_from t32_to t32_want <<<"$t32_case"
    t32_mut_out=$(t32_pair_contract "${selector/"$t32_from"/$t32_to}")
    if [ "$t32_mut_out" = " $t32_want" ]; then
      ok "T32 rewrite mutation: $t32_label rejected by its own check"
    else
      bad "T32 rewrite mutation: $t32_label" "got '${t32_mut_out:-<empty>}', want ' $t32_want'"
    fi
  done
fi

# Duplicate YAML keys can hide an override even when committed files look
# superficially right. Mutate one copied agent and require the shared T5
# validator to return the exact duplicate-key diagnostic. A crash, import error,
# empty glob, or unrelated diagnostic is a test failure, not a rejection.
if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import yaml' >/dev/null 2>&1; then
  skip "T5 duplicate-key mutation — YAML parser unavailable"
else
  t5_mut="$(mktemp -d)"
  CLEANUP_PATHS+=("$t5_mut")
  rm -rf "$t5_mut/agents"
  if ! cp -R agents "$t5_mut/agents"; then
    bad "T5 duplicate-key mutation" "copy failed"
  else
    python3 - "$t5_mut/agents/fc-qa-code.md" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("description:", "model: sonnet\nmodel: opus\ndescription:", 1)
open(p, "w", encoding="utf-8").write(s)
PY
    t5_mut_out=""
    if t5_mut_out=$(validate_role_frontmatter "$t5_mut" 2>&1); then
      if [ "$t5_mut_out" = "fc-qa-code:duplicate-keys" ]; then
        ok "T5 duplicate-key mutation returns expected diagnostic"
      else
        bad "T5 duplicate-key mutation" "got '${t5_mut_out:-<empty>}', want 'fc-qa-code:duplicate-keys'"
      fi
    else
      t5_mut_rc=$?
      bad "T5 duplicate-key mutation" "validator exited $t5_mut_rc: ${t5_mut_out:-<no diagnostic>}"
    fi
  fi
  # A permissive deny key ahead of the committed one: a first-wins parser would
  # let the role delegate, PyYAML keeps the last. Reject the ambiguity itself.
  rm -rf "$t5_mut/agents"
  if ! cp -R agents "$t5_mut/agents"; then
    bad "T5 duplicate deny-key mutation" "copy failed"
  else
    python3 - "$t5_mut/agents/fc-tech-lead.md" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("description:", "disallowedTools: Read\ndescription:", 1)
open(p, "w", encoding="utf-8").write(s)
PY
    if t5_mut_out=$(validate_role_frontmatter "$t5_mut" 2>&1); then
      if [ "$t5_mut_out" = "fc-tech-lead:duplicate-keys" ]; then
        ok "T5 duplicate deny-key mutation returns expected diagnostic"
      else
        bad "T5 duplicate deny-key mutation" "got '${t5_mut_out:-<empty>}', want 'fc-tech-lead:duplicate-keys'"
      fi
    else
      t5_mut_rc=$?
      bad "T5 duplicate deny-key mutation" "validator exited $t5_mut_rc: ${t5_mut_out:-<no diagnostic>}"
    fi
  fi
  rm -rf "$t5_mut"
fi

# ---------------------------------------------------------------- T33
# Natural-language, need-based composition is canonical in build-or-fix. The
# alarm checks all six routes and bounded return-to-origin behavior; it is not
# runtime proof that a model will classify every request correctly.
t33_err=""
classifier=$(sed -n '/^## Need classifier/,/^## /p' "$b")
echo "$classifier" | grep -qiE 'one discoverable fact.*look.*up|look.*up.*one discoverable fact' \
  || t33_err="$t33_err direct-fact-route"
echo "$classifier" | grep -qiE 'several places.*fc-research|fc-research.*several places' \
  || t33_err="$t33_err research-route"
echo "$classifier" | grep -qiE 'user-owned.*(requirement|decision).*fc-grill-me|fc-grill-me.*user-owned.*(requirement|decision)' \
  || t33_err="$t33_err grill-route"
echo "$classifier" | grep -qiE '(unresolved solution|approach|options).*fc-brainstorm|fc-brainstorm.*(unresolved solution|approach|options)' \
  || t33_err="$t33_err brainstorm-route"
echo "$classifier" | grep -qiE '(chosen consequential decision|adversarial confidence).*fc-second-opinion|fc-second-opinion.*(chosen consequential decision|adversarial confidence)' \
  || t33_err="$t33_err second-opinion-route"
echo "$classifier" | grep -qiE '(unexplained failure|unproven cause).*fc-debug|fc-debug.*(unexplained failure|unproven cause)' \
  || t33_err="$t33_err debug-route"
echo "$classifier" | grep -qiE 'return.*origin|originat(ing|or).*resume' \
  || t33_err="$t33_err return-to-origin"
echo "$classifier" | grep -qiE 'must not self-invoke|no self-invocation|never self-invoke' \
  || t33_err="$t33_err no-self-invocation"
echo "$classifier" | grep -qiE 'do not repeat|never repeat|no repeat' \
  || t33_err="$t33_err no-repeat"
echo "$classifier" | grep -qiE 'recurs|cycle' || t33_err="$t33_err no-cycles"
echo "$classifier" | grep -qiE 'fc-grill-me.*leaf.*any flow may call' \
  || t33_err="$t33_err grill-leaf-exception-missing"
brainstorm=skills/fc-brainstorm/SKILL.md
bs_panel=$(sed -n '/^## 2 — Panel/,/^## /p' "$brainstorm")
bs_spec=$(sed -n '/^## 5 — Spec/,/^## /p' "$brainstorm")
bs_caps=$(sed -n '/^## Caps/,/^## /p' "$brainstorm")
echo "$bs_panel" | grep -qE '^> .*Do not call `Agent`, `Skill`, `Workflow`, or delegate' \
  || t33_err="$t33_err brainstorm-panel-delegation-not-forbidden"
echo "$bs_spec" | grep -qiE 'another flow invoked.*return the approaches.*recommendation.*without writing or approving a spec' \
  || t33_err="$t33_err brainstorm-pipeline-not-approaches-only"
echo "$bs_spec" | grep -qiE 'invoked directly: once the user picks a direction, invoke `/fc-grill-me`' \
  || t33_err="$t33_err brainstorm-direct-flow-missing"
echo "$bs_spec" | grep -qiF 'return the approved spec and approval evidence' \
  && t33_err="$t33_err brainstorm-stale-approved-spec-handoff"
echo "$bs_spec" | grep -qF 'Hand off to `/fc-build-or-fix`' \
  && t33_err="$t33_err brainstorm-unconditional-build-handoff"
echo "$bs_spec" | grep -qiE 'only if the user invoked.*directly.*offer.*fc-build-or-fix' \
  || t33_err="$t33_err brainstorm-direct-invocation-not-distinguished"
echo "$bs_caps" | grep -qiE 'max 9 panel/review dispatches.*3 panel \+ (up to 3|≤3) re-dispatch \+ 1 cross-audit \+ 2 survey' \
  || t33_err="$t33_err brainstorm-cap-omits-diversity-round"
echo "$bs_caps" | grep -qiE 'descendants.*any depth' \
  || t33_err="$t33_err brainstorm-descendants-not-counted"
echo "$bs_caps" | grep -qiE 'pause.*user.*approval|user.*OK.*first' \
  || t33_err="$t33_err brainstorm-cap-expansion-not-approved"
if grep -q '^disable-model-invocation: true$' skills/fc-grill-me/SKILL.md; then
  t33_err="$t33_err grill-not-model-invocable"
fi
# Pointer docs must not grow a second copy of the canonical route table.
dup_classifier=$(git grep -lF '| One discoverable fact |' -- README.md .claude/CLAUDE.md 'wiki/*.md' agents/fc-pm.md \
  'skills/fc-brainstorm/SKILL.md' 2>/dev/null || true)
[ -z "$dup_classifier" ] || t33_err="$t33_err duplicated-classifier:$(echo "$dup_classifier" | tr '\n' ',')"
[ -z "$t33_err" ] && ok "T33 static contract alarm: six need routes + bounded return-to-origin" \
                   || bad "T33 need-composition prose contract" "missing:$t33_err"

# ---------------------------------------------------------------- T62
# fc-debug diagnoses an unexplained failure before anyone attempts a fix. Each
# clause of its six behaviors is a literal sentence scoped to its own section,
# so a stray mention elsewhere cannot satisfy it. As in T55, each removal
# mutation must produce exactly its own diagnostic, and mutations run only
# after the unmodified skill passes the control.
t62_labels=(
  record-caller record-expected-actual record-environment
  reproduce trace-known-good one-hypothesis three-experiments
  tracked-files-as-found no-masking no-commit no-delegation no-skill-invocation no-fixed-claim
  return-evidence return-root-cause return-file-line return-rejected-hypotheses return-regression-recipe
  blocked-with-evidence caller-pauses
  counter-not-reset direct-offers-build-or-fix
)
t62_sections=(record record record investigate investigate investigate investigate
  boundaries boundaries boundaries boundaries boundaries boundaries
  report report report report report blocked blocked after after)
t62_rules=(
  'Record the caller and resume point.'
  'Record expected vs. actual behavior.'
  'Record the environment.'
  'Reproduce the failure first.'
  'Trace the failing boundary against known-good behavior.'
  'Test one falsifiable hypothesis at a time.'
  'Run at most three experiments.'
  'Leave tracked files as found (scratch reproductions, or a scratch copy for instrumentation).'
  'Never mask a failure.'
  'Never commit.'
  'Never delegate.'
  'Never invoke another skill.'
  'Never claim "fixed".'
  'Return command/output evidence.'
  'State the root cause and your confidence in it.'
  'Cite `file:line` references.'
  'List rejected hypotheses.'
  'Give a regression-test recipe that the calling flow writes as its failing test.'
  'No reproduction, no access, or experiments exhausted: return BLOCKED with the evidence.'
  'The caller pauses.'
  "A diagnosis does not reset the caller's three-fix counter."
  'Invoked directly, fc-debug offers `/fc-build-or-fix` instead of launching it.'
)
t62_debug_contract() { # fc-debug SKILL.md text
  local record investigate boundaries report blocked after section i errors=""
  record=$(printf '%s\n' "$1" | sed -n '/^## Record$/,/^## /p')
  investigate=$(printf '%s\n' "$1" | sed -n '/^## Investigate$/,/^## /p')
  boundaries=$(printf '%s\n' "$1" | sed -n '/^## Boundaries$/,/^## /p')
  report=$(printf '%s\n' "$1" | sed -n '/^## Report$/,/^## /p')
  blocked=$(printf '%s\n' "$1" | sed -n '/^## Blocked$/,/^## /p')
  after=$(printf '%s\n' "$1" | sed -n '/^## After the diagnosis$/,/^## /p')
  for ((i=0; i<${#t62_rules[@]}; i++)); do
    case "${t62_sections[$i]}" in
      record) section="$record" ;;
      investigate) section="$investigate" ;;
      boundaries) section="$boundaries" ;;
      report) section="$report" ;;
      blocked) section="$blocked" ;;
      after) section="$after" ;;
    esac
    printf '%s\n' "$section" | grep -qF "${t62_rules[$i]}" \
      || errors="$errors ${t62_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t62_text=$(cat skills/fc-debug/SKILL.md 2>/dev/null)
t62_err=$(t62_debug_contract "$t62_text")
if [ -z "$t62_err" ]; then
  for ((t62_i=0; t62_i<${#t62_rules[@]}; t62_i++)); do
    t62_rule="${t62_rules[$t62_i]}"
    t62_mut="${t62_text/"$t62_rule"/}"
    t62_mut_out=$(t62_debug_contract "$t62_mut")
    if [ "$t62_mut_out" = " ${t62_labels[$t62_i]}" ]; then
      ok "T62 removal mutation: ${t62_labels[$t62_i]} rejected by its own check"
    else
      bad "T62 removal mutation: ${t62_labels[$t62_i]}" \
        "got '${t62_mut_out:-<empty>}', want ' ${t62_labels[$t62_i]}'"
    fi
  done
fi
[ -z "$t62_err" ] && ok "T62 static contract alarm: fc-debug diagnoses without fixing and returns to its caller" \
                   || bad "T62 fc-debug diagnosis contract" "missing:$t62_err"

# ---------------------------------------------------------------- T66
# fc-explain explains an existing project with readable diagrams tied to code
# evidence. Its eight behaviors and the Worker boundary suffix on every helper
# prompt are literal sentences scoped to their own sections, and fc-research's
# pointer to it must sit in fc-research's own "Do NOT use for" list, so a stray
# mention elsewhere cannot satisfy either. As T64 does for /fc-ship, the wiki Usage
# direct-command list and both installer "Available:" banners must name
# /fc-explain, and README line 3 must carry the live release badge. The skill
# stays within its approved 30 lines, counted byte-exactly so trailing blank
# lines count. As in T62, each mutation must produce exactly its own
# diagnostic, and mutations run only after the unmodified documents pass the
# control.
t66_labels=(
  infer-scope bottom-up-map default-views mermaid-only readable-diagrams
  after-each-diagram verify-evidence chat-output
  helper-worker-suffix research-pointer
  usage-direct-command readme-release-badge banner-sh banner-ps1 line-budget
)
t66_sections=(map map diagrams diagrams diagrams answer verify answer map research
  commands version sh ps1 budget)
t66_rules=(
  'Run in the main conversation. Infer the scope (the whole project, a subsystem, or one flow) and ask only when it is genuinely ambiguous.'
  'Build the component map with the bottom-up mapping contract in [design-check.md](../fc-build-or-fix/reference/design-check.md): read small scopes directly; for large ones use at most three read-only `Explore` helpers, each helper prompt ending with the Worker boundary suffix below. Keep the map for follow-ups and refresh its evidence before answering them.'
  'Default to one overview (containers or building blocks) plus one evidenced key flow; add a context, component drill-down, or deployment view only when useful or requested.'
  'Use fenced Mermaid only: `flowchart` for structure and `sequenceDiagram` for interactions. No experimental C4 or `architecture-beta`, and never ASCII art.'
  'Keep each diagram professional and readable: a title, scope, and legend; one abstraction level; 5–12 nodes, split above 15; short responsibility labels; labeled directional arrows; consistent shapes; minimal styling and never color-only meaning; citations beside nodes, not inside them.'
  'After each diagram give the takeaway, a short walkthrough, and a component table with file links. Separate verified facts, inferences, and unknowns, and end with where to start reading.'
  'Trace every node and edge to evidence. Parse or render only with an already-installed renderer (never install one or upload source), with at most two fix attempts; otherwise state "not render-checked".'
  'Answer in chat; write a repository file or publish a page only on request.'
  '> Perform the assigned work yourself. Do not call `Agent`, `Skill`, `Workflow`, or delegate any part of the task.'
  "explaining a project's structure with diagrams (use /fc-explain)"
  '`/fc-explain`'
  '[![Release](https://img.shields.io/github/v/release/D0n9X1n/feature-crew?sort=semver)](https://github.com/D0n9X1n/feature-crew/releases/latest)'
  '/fc-explain'
  '/fc-explain'
  30
)
t66_load() { # file -> t66_loaded, byte-exact: $(cat) alone drops trailing blank lines
  t66_loaded=$(cat "$1" 2>/dev/null; printf x)
  t66_loaded=${t66_loaded%x}
}
t66_explain_contract() { # fc-explain, fc-research, README, install.sh, install.ps1, wiki Usage text
  local map diagrams verify answer pointer commands version sh ps1 lines section i errors=""
  map=$(printf '%s\n' "$1" | sed -n '/^## Scope and map$/,/^## /p')
  diagrams=$(printf '%s\n' "$1" | sed -n '/^## Diagrams$/,/^## /p')
  verify=$(printf '%s\n' "$1" | sed -n '/^## Verify$/,/^## /p')
  answer=$(printf '%s\n' "$1" | sed -n '/^## Answer$/,/^## /p')
  lines=$(printf '%s' "$1" | wc -l | tr -d ' ')
  # Only fc-research's own frontmatter "Do NOT use for" list counts.
  pointer=$(printf '%s\n' "$2" | awk '/^---$/{c++; if(c==2) exit; next} c==1' \
    | grep '^description:' | sed -n 's/.*Do NOT use for //p')
  commands=$(printf '%s\n' "$6" | sed -n '/^## Describe the need/,/^## /p')
  version=$(printf '%s\n' "$3" | sed -n '3p')
  sh=$(printf '%s\n' "$4" | sed -n '/Available: \/fc-/,/delegate to an fc-/p')
  ps1=$(printf '%s\n' "$5" | sed -n '/Available: \/fc-/,/delegate to an fc-/p')
  for ((i=0; i<${#t66_rules[@]}; i++)); do
    case "${t66_sections[$i]}" in
      map) section="$map" ;;
      diagrams) section="$diagrams" ;;
      verify) section="$verify" ;;
      answer) section="$answer" ;;
      research) section="$pointer" ;;
      commands) section="$commands" ;;
      version) section="$version" ;;
      sh) section="$sh" ;;
      ps1) section="$ps1" ;;
      budget)
        [ "$lines" -le "${t66_rules[$i]}" ] || errors="$errors ${t66_labels[$i]}"
        continue ;;
    esac
    printf '%s\n' "$section" | grep -qF -- "${t66_rules[$i]}" \
      || errors="$errors ${t66_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t66_load skills/fc-explain/SKILL.md
t66_explain_text=$t66_loaded
t66_research_text=$(cat skills/fc-research/SKILL.md 2>/dev/null)
t66_readme_text=$(cat README.md 2>/dev/null)
t66_usage_text=$(cat wiki/Usage.md 2>/dev/null)
t66_sh_text=$(cat install.sh 2>/dev/null)
t66_ps1_text=$(cat install.ps1 2>/dev/null)
t66_err=$(t66_explain_contract "$t66_explain_text" "$t66_research_text" \
  "$t66_readme_text" "$t66_sh_text" "$t66_ps1_text" "$t66_usage_text")
if [ -z "$t66_err" ]; then
  t66_root=$(mktemp -d)
  CLEANUP_PATHS+=("$t66_root")
  for ((t66_i=0; t66_i<${#t66_rules[@]}; t66_i++)); do
    t66_rule="${t66_rules[$t66_i]}"
    t66_kind=removal
    t66_explain_mut="$t66_explain_text"
    t66_research_mut="$t66_research_text"
    t66_readme_mut="$t66_readme_text"
    t66_usage_mut="$t66_usage_text"
    t66_sh_mut="$t66_sh_text"
    t66_ps1_mut="$t66_ps1_text"
    case "${t66_sections[$t66_i]}" in
      research) t66_research_mut="${t66_research_mut/"$t66_rule"/}" ;;
      commands) t66_usage_mut="${t66_usage_mut/"$t66_rule"/}" ;;
      version) t66_readme_mut="${t66_readme_mut/"$t66_rule"/}" ;;
      sh) t66_sh_mut="${t66_sh_mut/"$t66_rule"/}" ;;
      ps1) t66_ps1_mut="${t66_ps1_mut/"$t66_rule"/}" ;;
      budget)
        # A real copy one line over budget, padded with blank lines and read
        # back the same way as the skill, so trailing blank lines cannot hide.
        t66_kind="$((t66_rule + 1))-line copy"
        printf '%s' "$t66_explain_text" > "$t66_root/SKILL.md"
        t66_pad=$((t66_rule + 1 - $(wc -l < "$t66_root/SKILL.md")))
        for ((t66_j=0; t66_j<t66_pad; t66_j++)); do printf '\n' >> "$t66_root/SKILL.md"; done
        t66_load "$t66_root/SKILL.md"
        t66_explain_mut=$t66_loaded
        ;;
      *) t66_explain_mut="${t66_explain_mut/"$t66_rule"/}" ;;
    esac
    t66_mut_out=$(t66_explain_contract "$t66_explain_mut" "$t66_research_mut" \
      "$t66_readme_mut" "$t66_sh_mut" "$t66_ps1_mut" "$t66_usage_mut")
    if [ "$t66_mut_out" = " ${t66_labels[$t66_i]}" ]; then
      ok "T66 ${t66_kind} mutation: ${t66_labels[$t66_i]} rejected by its own check"
    else
      bad "T66 ${t66_kind} mutation: ${t66_labels[$t66_i]}" \
        "got '${t66_mut_out:-<empty>}', want ' ${t66_labels[$t66_i]}'"
    fi
  done
  rm -rf "$t66_root"
fi
[ -z "$t66_err" ] && ok "T66 static contract alarm: fc-explain explains from code evidence with readable Mermaid diagrams; wiki Usage entry, README release badge, banners, and 30-line budget pinned" \
                   || bad "T66 fc-explain explanation contract" "missing:$t66_err"
# A typed version goes stale on the next release (v5.2.1 sat in the README
# through v5.3.0); the release badge is the only version the README shows.
t66_typed=$(grep -noE '(^|[^0-9A-Za-z.])v[0-9]+[.][0-9]+[.][0-9]+' README.md wiki/*.md | head -3 | tr '\n' ' ')
[ -z "$t66_typed" ] && ok "T66 README and wiki show no typed version; the release badge is live" \
                    || bad "T66 README typed version" "found: $t66_typed"
# The README says MIT licensed; a LICENSE file and a badge must back the claim.
t66_lic=""
head -1 LICENSE 2>/dev/null | grep -qx 'MIT License' || t66_lic="$t66_lic license-file-missing"
grep -qF 'Permission is hereby granted, free of charge' LICENSE 2>/dev/null || t66_lic="$t66_lic mit-grant-missing"
sed -n 3p README.md | grep -qF '](LICENSE)' || t66_lic="$t66_lic readme-license-badge-missing"
[ -z "$t66_lic" ] && ok "T66 README's MIT claim is backed by LICENSE and a badge" \
                  || bad "T66 license" "missing:$t66_lic"

# ---------------------------------------------------------------- T34
# Reject obsolete track/pin language from active shipped content. Skill model
# pins in frontmatter are rejected separately by T71.
t34_err=""
stale_track=$(printf 'Tri%s' 'vial')
stale_track_files=$(git grep -l -w "$stale_track" -- README.md .claude/CLAUDE.md 'wiki/*.md' agents '*.sh' '*.ps1' '.github/workflows/*' 'skills/**' 2>/dev/null || true)
[ -z "$stale_track_files" ] || t34_err="$t34_err stale-track:$(echo "$stale_track_files" | tr '\n' ',')"
stale_pins=$(git grep -lE 'review (agents|roles).*(pinned|model: sonnet)|pinned to `?model: sonnet|review-family model|review family|different model family|session default model' -- \
  README.md .claude/CLAUDE.md 'wiki/*.md' agents install.sh install.ps1 '.github/workflows/*' 'skills/fc-build-or-fix/**' 'skills/fc-brainstorm/**' 'skills/fc-research/**' 'skills/fc-update/**' 2>/dev/null || true)
[ -z "$stale_pins" ] || t34_err="$t34_err stale-role-pin:$(echo "$stale_pins" | tr '\n' ',')"
[ -z "$t34_err" ] && ok "T34 no stale legacy-track or role-pin wording in active shipped content" \
                   || bad "T34 stale framework wording" "issues:$t34_err"

# ---------------------------------------------------------------- T55
# Runtime evidence and environment assumptions belong in the linked reference;
# unrelated mentions outside these sections must not satisfy the contract.
t55_err=""
provenance=skills/fc-build-or-fix/reference/gate-provenance.md
echo "$selector" | grep -qF '](gate-provenance.md)' \
  || t55_err="$t55_err provenance-reference-not-linked"
if [ -f "$provenance" ]; then
  record=$(sed -n '/^## Read the record/,/^## /p' "$provenance")
  families=$(sed -n '/^## Candidates and families/,/^## /p' "$provenance")
  assumptions=$(sed -n '/^## Environment assumptions/,/^## /p' "$provenance")
  grep -qF '~/.claude/projects/<cwd-slug>/<session-id>/subagents/agent-<agentId>.jsonl' <<< "$record" \
    || t55_err="$t55_err subagent-record-path-missing"
  grep -qF '.message.model' <<< "$record" || t55_err="$t55_err runtime-model-field-missing"
  grep -qiE 'meta.json.*requested alias.*not.*runtime' <<< "$record" \
    || t55_err="$t55_err metadata-alias-not-distinguished"
  grep -qiE 'unreadable record.*unknown provenance' <<< "$record" \
    || t55_err="$t55_err unreadable-record-not-unknown"
  grep -qiE 'harness without this record.*own per-dispatch record.*unknown' <<< "$record" \
    || t55_err="$t55_err other-harness-record-missing"
  # The pair is the agent's choice; no harness picker section remains (#57).
  grep -qF 'modelPicker' "$provenance" && t55_err="$t55_err stale-picker-section"
  echo "$families" | grep -qiE 'non-Claude id.*requires.*verified.*mapping|without.*(reliable|verified).*mapping.*unknown' \
    && t55_err="$t55_err verified-mapping-still-required"
  for assumption in 2.1.251 CLAUDE_CODE_SUBAGENT_MODEL_FORCE availableModels 'fallback chains' 'alias-remapping gateways'; do
    echo "$assumptions" | grep -qF "$assumption" \
      || t55_err="$t55_err missing-assumption:$assumption"
  done
  echo "$assumptions" | grep -qiE 'CLAUDE_CODE_SUBAGENT_MODEL_FORCE.*unset' \
    || t55_err="$t55_err force-unset-not-required"
  [ "$(printf '%s\n' "$assumptions" | grep -c '^- In Claude Code, require')" = 2 ] \
    || t55_err="$t55_err claude-code-prereqs-not-scoped"
  echo "$assumptions" | grep -qF 'If these Claude Code prerequisites cannot be verified, stop the gate' \
    || t55_err="$t55_err claude-code-prereqs-not-fail-closed"
else
  t55_err="$t55_err gate-provenance-missing"
fi
# Pin the caller's choice, not a fixed author family. Each call site must use
# the canonical default so a GPT session is not silently moved to Opus.
echo "$selector" | grep -qiE 'authoring dispatches.*explicit.*`model`.*default.*first candidate in the session.s own family.*otherwise the first candidate.*unless the user chose another' \
  || t55_err="$t55_err session-authoring-alias-default-missing"
complex_flow=$(sed -n '/^## Flow/,/^## /p' skills/fc-build-or-fix/reference/complex-track.md)
architect_dispatch=$(echo "$complex_flow" | grep -E '^5\. ')
developer_dispatch=$(echo "$complex_flow" | grep -E '^8\. ')
synthesis_dispatch=$(sed -n '/^## Phase 2/,/^## /p' skills/fc-research/SKILL.md)
echo "$architect_dispatch" | grep -qE 'fc-architect.*explicit.*`model` override.*authoring rule.*`/fc-build-or-fix`' \
  || t55_err="$t55_err architect-authoring-rule-not-linked"
echo "$developer_dispatch" | grep -qE 'fc-developer.*explicit.*`model` override.*authoring rule.*`/fc-build-or-fix`' \
  || t55_err="$t55_err developer-authoring-rule-not-linked"
echo "$synthesis_dispatch" | grep -qE 'general-purpose.*explicit.*`model` override.*authoring rule.*`/fc-build-or-fix`' \
  || t55_err="$t55_err synthesis-authoring-rule-not-linked"
for authoring_site in architect developer synthesis; do
  case "$authoring_site" in
    architect) authoring_text="$architect_dispatch" ;;
    developer) authoring_text="$developer_dispatch" ;;
    synthesis) authoring_text="$synthesis_dispatch" ;;
  esac
  echo "$authoring_text" | grep -qE 'model: *(opus|sonnet|haiku|fable)' \
    && t55_err="$t55_err $authoring_site:hardcoded-authoring-alias"
done
# Delegation can hide contributors from the dispatched agent's own record.
# Keep these literal contract sentences scoped to their operative sections.
# Removal mutations below must produce exactly their own diagnostic, not merely
# some failure, and run only after the unmodified documents pass the control.
t55_boundary_labels=(
  gated-prompts refuter-prompts authoring-call-boundary reviewer-call-boundary
  artifact-change-contributor recursive-records missing-child-records in-record-skills
  author-child-family-set reviewer-child-family-set disjoint-family-sets
  child-record-link child-link-observation-scope unresolved-child-link
)
t55_boundary_sections=(dispatch refute record record record record record record families families families record record record)
t55_boundary_rules=(
  'Every authoring dispatch and every hard-gate review prompt ends with: "Do not call `Agent`, `Skill`, `Workflow`, or delegate any part of the task."'
  'Do not call `Agent`, `Skill`, `Workflow`, or delegate any part of the task.'
  'Only `Agent` or `Workflow` calls made to produce or change the artifact contribute to its author set.'
  'Gate reviews, validators and refuters, and their children, stay in reviewer sets when they only report findings, even if their calls sit in the main-session record; using their findings in a later fix does not make them authors.'
  'A call that changes the artifact is an authoring contributor, whoever made it; if it also reviewed, keep it in both sets.'
  'Read each relevant authoring or review child record recursively, including forked `Skill` runs.'
  'A child record that cannot be found or read makes provenance unknown: for an author, the gate is unsatisfied; for a reviewer, that review fails its checks and the selector'"'"'s failover applies.'
  'A `Skill` call without a fork stays in the same record.'
  'Authoring children join the author family set at every depth, according to their task rather than the parent record.'
  'Children doing review join the set for that reviewer at every depth, not the author set unless they changed the artifact.'
  'Every model in a reviewer set must be known and outside the author family set.'
  'Match `.toolUseId` in child `agent-<agentId>.meta.json` to the spawning `Agent` tool_use `.id` in the parent record, then read the matching `agent-<agentId>.jsonl`.'
  'This child-record link has been observed for depth-1 `Agent` calls only; `Workflow` children and depth 2 or greater have not been observed.'
  'If this link cannot locate a contributor record, provenance is unknown, with the same author and reviewer outcomes.'
)
t55_delegation_contract() { # build-or-fix, second-opinion, provenance text
  local dispatch refute record families section i errors=""
  dispatch=$(printf '%s\n' "$1" | sed -n '/^## Dispatch rules/,/^## /p')
  refute=$(printf '%s\n' "$2" | sed -n '/^## 3 — Refute/,/^## /p' | grep '^> ')
  record=$(printf '%s\n' "$3" | sed -n '/^## Read the record/,/^## /p')
  families=$(printf '%s\n' "$3" | sed -n '/^## Candidates and families/,/^## /p')
  for ((i=0; i<${#t55_boundary_rules[@]}; i++)); do
    case "${t55_boundary_sections[$i]}" in
      dispatch) section="$dispatch" ;;
      refute) section="$refute" ;;
      record) section="$record" ;;
      families) section="$families" ;;
    esac
    grep -qF "${t55_boundary_rules[$i]}" <<< "$section" \
      || errors="$errors ${t55_boundary_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t55_build_text=$(cat skills/fc-build-or-fix/SKILL.md skills/fc-build-or-fix/reference/gates-and-dispatch.md)
t55_refuter_text=$(cat skills/fc-second-opinion/SKILL.md)
t55_provenance_text=$(cat "$provenance" 2>/dev/null)
t55_boundary_out=$(t55_delegation_contract "$t55_build_text" "$t55_refuter_text" "$t55_provenance_text")
t55_err="$t55_err$t55_boundary_out"
if [ -z "$t55_boundary_out" ]; then
  for ((t55_i=0; t55_i<${#t55_boundary_rules[@]}; t55_i++)); do
    t55_rule="${t55_boundary_rules[$t55_i]}"
    t55_build_mut="$t55_build_text"
    t55_refuter_mut="$t55_refuter_text"
    t55_provenance_mut="$t55_provenance_text"
    case "${t55_boundary_sections[$t55_i]}" in
      dispatch) t55_build_mut="${t55_build_mut/"$t55_rule"/}" ;;
      refute) t55_refuter_mut="${t55_refuter_mut/"$t55_rule"/}" ;;
      *) t55_provenance_mut="${t55_provenance_mut/"$t55_rule"/}" ;;
    esac
    t55_mut_out=$(t55_delegation_contract "$t55_build_mut" "$t55_refuter_mut" "$t55_provenance_mut")
    if [ "$t55_mut_out" = " ${t55_boundary_labels[$t55_i]}" ]; then
      ok "T55 removal mutation: ${t55_boundary_labels[$t55_i]} rejected by its own check"
    else
      bad "T55 removal mutation: ${t55_boundary_labels[$t55_i]}" \
        "got '${t55_mut_out:-<empty>}', want ' ${t55_boundary_labels[$t55_i]}'"
    fi
  done
fi
[ -z "$t55_err" ] && ok "T55 static contract alarm: recorded-model provenance + pinned authors" \
                   || bad "T55 provenance reference and author dispatch contract" "missing:$t55_err"

# ---------------------------------------------------------------- T56
# One mandatory suffix shared by all three phases closes recursive delegation;
# the Phase 1 profile and the invocation-wide budget are separate safeguards.
t56_err=""
research=skills/fc-research/SKILL.md
workers=$(sed -n '/^## Worker boundary/,/^## /p' "$research")
search_phase=$(sed -n '/^## Phase 1/,/^## /p' "$research")
research_caps=$(sed -n '/^## Caps/,/^## /p' "$research")
echo "$workers" | grep -qiE 'append.*suffix.*every worker prompt.*Phases 1, 2 and 3' \
  || t56_err="$t56_err no-shared-worker-suffix"
echo "$workers" | grep -qE '^> .*Do not call `Agent`, `Skill`, `Workflow`, or delegate' \
  || t56_err="$t56_err worker-delegation-not-forbidden"
echo "$search_phase" | grep -qiE 'prefer.*`Explore`.*no `Agent` tool' \
  || t56_err="$t56_err phase1-does-not-prefer-explore"
echo "$search_phase" | grep -qE '^> Return raw findings only\.' \
  || t56_err="$t56_err phase1-not-raw-findings"
echo "$research_caps" | grep -qiE 'max 5 dispatches.*descendants.*any depth' \
  || t56_err="$t56_err descendant-dispatches-not-counted"
echo "$research_caps" | grep -qiE 'pause.*user.*approval|user.*OK.*first' \
  || t56_err="$t56_err cap-expansion-not-approved"
# The focused path drops the fan-out, never the safeguards: one pinned author,
# one selector-chosen validator, raw evidence, the shared suffix, the cap, and
# one revise cycle. Scope the clauses to the intro that chooses the path;
# removal mutations run only after the control passes and must each produce
# exactly their own diagnostic.
t56_focused_labels=(
  focused-author-model focused-raw-evidence focused-validator-selector
  focused-safeguards focused-broader-full-pipeline
)
t56_focused_rules=(
  'For one bounded question or angle, dispatch one author with an explicit `model` override from the authoring rule in `/fc-build-or-fix` to search and synthesize in the Phase 2 format; record its actual author model for the selector.'
  'The author returns raw evidence beside the synthesis: each claim with a concrete source (`file:line`, URL, or command output).'
  'One validator chosen by the canonical selector then checks both as in Phase 3: two dispatches.'
  'The Worker boundary suffix, the five-dispatch cap, and one revise cycle still apply.'
  'Broader questions keep the full pipeline below.'
)
t56_focused_contract() { # research text
  local intro i errors=""
  intro=$(printf '%s\n' "$1" | sed -n '/^# fc-research$/,/^## /p')
  for ((i=0; i<${#t56_focused_rules[@]}; i++)); do
    printf '%s\n' "$intro" | grep -qF "${t56_focused_rules[$i]}" \
      || errors="$errors ${t56_focused_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t56_research_text=$(cat "$research")
t56_focused_out=$(t56_focused_contract "$t56_research_text")
t56_err="$t56_err$t56_focused_out"
if [ -z "$t56_focused_out" ]; then
  for ((t56_i=0; t56_i<${#t56_focused_rules[@]}; t56_i++)); do
    t56_rule="${t56_focused_rules[$t56_i]}"
    t56_research_mut="${t56_research_text/"$t56_rule"/}"
    t56_mut_out=$(t56_focused_contract "$t56_research_mut")
    if [ "$t56_mut_out" = " ${t56_focused_labels[$t56_i]}" ]; then
      ok "T56 removal mutation: ${t56_focused_labels[$t56_i]} rejected by its own check"
    else
      bad "T56 removal mutation: ${t56_focused_labels[$t56_i]}" \
        "got '${t56_mut_out:-<empty>}', want ' ${t56_focused_labels[$t56_i]}'"
    fi
  done
fi
[ -z "$t56_err" ] && ok "T56 static contract alarm: research workers cannot delegate past the cap" \
                   || bad "T56 research dispatch boundary" "missing:$t56_err"

# ---------------------------------------------------------------- T57
# Tool frontmatter ends with the loading turn. The standalone skills promise a
# read-only policy, not shell-write isolation, and pin no model (issue #54).
t57_err=""
for skill in fc-review fc-second-opinion; do
  f="skills/$skill/SKILL.md"
  intro=$(sed -n "/^# $skill\$/,/^## /p" "$f")
  grep -qi 'by construction' "$f" && t57_err="$t57_err $skill:construction-claim"
  echo "$intro" | grep -qi 'read-only by policy' || t57_err="$t57_err $skill:policy-missing"
  echo "$intro" | grep -qiE 'frontmatter removes.*`Write`.*`Edit`.*`NotebookEdit`.*only for the turn that loads the skill' \
    || t57_err="$t57_err $skill:tool-restriction-lifetime-missing"
  echo "$intro" | grep -qiE '`model` override.*only for that turn' \
    && t57_err="$t57_err $skill:stale-model-override-claim"
  echo "$intro" | grep -qiE 'Bash and PowerShell.*write-capable' \
    || t57_err="$t57_err $skill:shell-write-limit-unacknowledged"
done
refute=$(sed -n '/^## 3 — Refute/,/^## /p' skills/fc-second-opinion/SKILL.md)
echo "$refute" | grep -qiE 'each refuter.*explicit.*`model` override.*selector.*`/fc-build-or-fix`' \
  || t57_err="$t57_err refuter-selector-override-missing"
# Review lenses carry their own model: an unpinned lens runs whatever the
# harness resolves, and an excluded lens must never read as PASS. Scope the
# clauses to the lens section; each removal mutation must produce exactly its
# own diagnostic, and runs only after the unmodified skill passes the control.
t57_lens_labels=(
  lens-always-dispatched lens-every-finding lens-inline-notes-same-session lens-selector-model
  lens-unknown-author-advisory lens-recorded-model-exclusion lens-zero-usable-unavailable
)
t57_lens_rules=(
  'Dispatch at least one lens subagent for every review, whatever the diff size; add parallel lenses when the diff is large.'
  'One lens per agent; each returns every finding that has a failure scenario, most severe first.'
  'Notes the main session writes itself are labeled same-session and never count as the independent review.'
  'Every lens dispatch carries an explicit `model` override chosen by the canonical selector in `/fc-build-or-fix` when the artifact has a known model author.'
  'For a human or unknown author, request the first candidate and label the review advisory with independence unverified.'
  'Read the recorded model of each lens as [gate-provenance.md](../fc-build-or-fix/reference/gate-provenance.md) describes and exclude any result with missing or unknown provenance or a model in the author family.'
  'Zero usable lenses makes the review unavailable, never PASS or an inline review.'
)
t57_lens_contract() { # review text
  local lenses i errors=""
  lenses=$(printf '%s\n' "$1" | sed -n '/^## 2 — Pick lenses/,/^## /p')
  for ((i=0; i<${#t57_lens_rules[@]}; i++)); do
    printf '%s\n' "$lenses" | grep -qF "${t57_lens_rules[$i]}" \
      || errors="$errors ${t57_lens_labels[$i]}"
  done
  # A one-clue lens would cap the uncapped report at one finding per lens.
  printf '%s\n' "$lenses" | grep -qi 'one-clue' && errors="$errors lens-one-clue-returned"
  # Issue #55: a size-gated dispatch let small diffs be reviewed inline, same-family.
  printf '%s\n' "$lenses" | grep -qF 'Run lenses as parallel subagents when the diff is large.' \
    && errors="$errors lens-size-gated-dispatch"
  printf '%s\n' "$errors"
}
t57_review_text=$(cat skills/fc-review/SKILL.md)
t57_lens_out=$(t57_lens_contract "$t57_review_text")
t57_err="$t57_err$t57_lens_out"
if [ -z "$t57_lens_out" ]; then
  for ((t57_i=0; t57_i<${#t57_lens_rules[@]}; t57_i++)); do
    t57_rule="${t57_lens_rules[$t57_i]}"
    t57_review_mut="${t57_review_text/"$t57_rule"/}"
    t57_mut_out=$(t57_lens_contract "$t57_review_mut")
    if [ "$t57_mut_out" = " ${t57_lens_labels[$t57_i]}" ]; then
      ok "T57 removal mutation: ${t57_lens_labels[$t57_i]} rejected by its own check"
    else
      bad "T57 removal mutation: ${t57_lens_labels[$t57_i]}" \
        "got '${t57_mut_out:-<empty>}', want ' ${t57_lens_labels[$t57_i]}'"
    fi
  done
fi
[ -z "$t57_err" ] && ok "T57 static contract alarm: honest read-only policy + explicit refuter and lens models" \
                   || bad "T57 standalone review policy contract" "missing:$t57_err"

# ---------------------------------------------------------------- T65
# Run discipline loads at entry and on resume. Each clause is checked inside
# its own section, so an unrelated mention elsewhere cannot satisfy it; each
# removal mutation must produce exactly its own diagnostic, and runs only after
# the unmodified documents pass the control.
t65_err=""
discipline=skills/fc-build-or-fix/reference/run-discipline.md
[ -f "$discipline" ] || t65_err="$t65_err run-discipline-missing"
t65_labels=(
  run-discipline-pointer
  feedback-checked-against-code-and-spec feedback-reproduce-before-fix feedback-reject-unsupported
  checkpoint-refresh-git-private checkpoint-contents checkpoint-resume-reconcile
  runtime-proof-executed runtime-proof-static-insufficient runtime-proof-unavailable-not-done
  runtime-proof-non-behavioral-na
)
t65_sections=(pointer feedback feedback feedback checkpoint checkpoint checkpoint runtime runtime runtime runtime)
t65_rules=(
  'Load [reference/run-discipline.md](reference/run-discipline.md) at entry and on resume.'
  'Check every incoming finding, such as QA results or PR comments, against the code and spec before acting on it.'
  'Reproduce a runnable failure before fixing it.'
  'Reject or defer an unsupported claim with a stated reason.'
  'After each task or gate transition, and before a requested handoff or compaction, refresh a checkpoint of at most 25 lines at `$(git rev-parse --git-path fc-checkpoint.md)`, which is git-private and worktree-local.'
  'Record worktree and HEAD, approvals, stage, next action, blockers, and evidence and provenance links.'
  'On resume, reconcile HEAD, status, and diff against it, and re-verify stale evidence.'
  'Changed user-visible behavior needs actual CLI/API execution or rendered interaction, with output or screenshot evidence.'
  'Existing end-to-end evidence counts; static or unit tests alone do not.'
  'If the runtime is unavailable, do not claim done.'
  'Non-behavioral changes state "N/A".'
)
t65_discipline_contract() { # build-or-fix text, run-discipline text
  local pointer feedback checkpoint runtime section i errors=""
  pointer=$(printf '%s\n' "$1" | sed -n '/^# fc-build-or-fix$/,/^## /p')
  feedback=$(printf '%s\n' "$2" | sed -n '/^## Feedback/,/^## /p')
  checkpoint=$(printf '%s\n' "$2" | sed -n '/^## Checkpoint/,/^## /p')
  runtime=$(printf '%s\n' "$2" | sed -n '/^## Runtime proof/,/^## /p')
  for ((i=0; i<${#t65_rules[@]}; i++)); do
    case "${t65_sections[$i]}" in
      pointer) section="$pointer" ;;
      feedback) section="$feedback" ;;
      checkpoint) section="$checkpoint" ;;
      runtime) section="$runtime" ;;
    esac
    printf '%s\n' "$section" | grep -qF "${t65_rules[$i]}" \
      || errors="$errors ${t65_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t65_build_text=$(cat skills/fc-build-or-fix/SKILL.md)
t65_discipline_text=$(cat "$discipline" 2>/dev/null)
t65_out=$(t65_discipline_contract "$t65_build_text" "$t65_discipline_text")
t65_err="$t65_err$t65_out"
if [ -z "$t65_err" ]; then
  for ((t65_i=0; t65_i<${#t65_rules[@]}; t65_i++)); do
    t65_rule="${t65_rules[$t65_i]}"
    t65_build_mut="$t65_build_text"
    t65_discipline_mut="$t65_discipline_text"
    case "${t65_sections[$t65_i]}" in
      pointer) t65_build_mut="${t65_build_mut/"$t65_rule"/}" ;;
      *) t65_discipline_mut="${t65_discipline_mut/"$t65_rule"/}" ;;
    esac
    t65_mut_out=$(t65_discipline_contract "$t65_build_mut" "$t65_discipline_mut")
    if [ "$t65_mut_out" = " ${t65_labels[$t65_i]}" ]; then
      ok "T65 removal mutation: ${t65_labels[$t65_i]} rejected by its own check"
    else
      bad "T65 removal mutation: ${t65_labels[$t65_i]}" \
        "got '${t65_mut_out:-<empty>}', want ' ${t65_labels[$t65_i]}'"
    fi
  done
fi
[ -z "$t65_err" ] && ok "T65 static contract alarm: feedback checks, resumable checkpoints, runtime proof" \
                   || bad "T65 run-discipline contract" "missing:$t65_err"

# ---------------------------------------------------------------- T70
# v5.2.1 prompt audit: QA and review reports list every blocking finding,
# worker length caps become guidance, cost telemetry records dispatch tokens
# and recorded models, and routing descriptions say when not to use a role.
# Section-scoped like T61: each clause counts only in its own section, the
# wording it replaced must stay gone, and after the unmodified documents pass,
# removing one clause must produce exactly its own diagnostic.
t70_err=""
t70_doc_bof=skills/fc-build-or-fix/SKILL.md
t70_doc_gates=skills/fc-build-or-fix/reference/gates-and-dispatch.md
t70_doc_qacode=agents/fc-qa-code.md
t70_doc_qaspec=agents/fc-qa-spec.md
t70_doc_review=skills/fc-review/SKILL.md
t70_doc_research=skills/fc-research/SKILL.md
t70_doc_brainstorm=skills/fc-brainstorm/SKILL.md
t70_doc_complex=skills/fc-build-or-fix/reference/complex-track.md
t70_doc_meta=skills/fc-build-or-fix/reference/meta-work-cap.md
t70_doc_grill=skills/fc-grill-me/SKILL.md
t70_doc_lead=agents/fc-tech-lead.md
t70_doc_architect=agents/fc-architect.md
t70_doc_pm=agents/fc-pm.md
t70_doc_developer=agents/fc-developer.md
t70_docs=(bof gates qacode qaspec review research brainstorm complex meta grill lead architect pm developer)
# label|doc|section start|section end|clause
t70_rules=(
  'bof-description-routes|bof|^name: fc-build-or-fix$|^---$|Do NOT use for an open question whose primary need is facts (look them up, or use /fc-research), an approach (use /fc-brainstorm), or review of an artifact this pipeline did not produce (use /fc-review).'
  'qa-verdict-lists-blockers|gates|^## One-clue mode$|^## |List every blocking finding, each CRITICAL and each unmet or untested requirement, because each one blocks on its own; otherwise report the single most material finding.'
  'qa-code-lists-blockers|qacode|^## Report format$|^## |List every CRITICAL finding and, on Standard, every spec gap, one block each: each blocks on its own.'
  'qa-spec-lists-violations|qaspec|^## Report format$|^## |List every violated or untested requirement, one block each: each one blocks the gate on its own, and nothing collects deferred findings.'
  'review-reports-every-finding|review|^## 3 — Report$|^## |Report every finding that has a failure scenario; keep lower-severity ones to one line each.'
  'research-worker-no-padding|research|^## Phase 1|^## |Do not synthesize, do not recommend. If a search returns nothing relevant, say so explicitly rather than padding.'
  'research-synthesis-concise|research|^## Phase 2|^## |Surface disagreements between inputs rather than averaging them. Keep it concise.'
  'brainstorm-comparable-length|brainstorm|^## 2 — Panel$|^## |argue your stance. Keep it short enough to compare side by side.'
  'cost-line|gates|^## Cost telemetry$|^## |Standard and Complex append `Cost: <N> dispatches, ~<T> dispatch tokens, ~<M> min wall-clock, models: <recorded models>` to the PR description'
  'complex-cost-pointer|complex|^## Flow$|^## |Append the `Cost:` line defined in `/fc-build-or-fix` to the PR description.'
  'research-cost-line|research|^## Output$|^## |Cost: <N> dispatches, ~<T> dispatch tokens, ~<M> min wall-clock, models: <recorded models>'
  'meta-cap-every-skill|meta|^## Numeric caps$|^## |not a named list, so a new skill cannot add orchestration text outside the cap.'
  'grill-user-owned-scope|grill|^# fc-grill-me$|^## |Interview the user about each user-owned decision this work depends on until you reach a shared understanding.'
  'lead-approve-quickly|lead|^## Rules$|^## |- If the work is genuinely good, approve quickly.'
  'architect-project-tests|architect|^## Phase 1|^## |define the test before the implementation, using the kinds of test the project already runs where they fit.'
  'pm-main-session-only|pm|^---$|^---$|role for the main session: selects Just Do It/Standard/Complex and runs /fc-build-or-fix. Never dispatch it as a subagent'
  'architect-when-not|architect|^---$|^---$|Dispatched by /fc-build-or-fix with the spec inline; not for ad-hoc design questions.'
  'developer-when-not|developer|^---$|^---$|Dispatched by /fc-build-or-fix with the task text inline; not for open-ended coding requests.'
  'qa-spec-when-not|qaspec|^---$|^---$|(one-clue mode). Dispatched by /fc-build-or-fix at a hard gate; for ad-hoc review use /fc-review.'
  'qa-code-when-not|qacode|^---$|^---$|quality only on Complex. Dispatched by /fc-build-or-fix at a hard gate; for ad-hoc review use /fc-review.'
  'lead-when-not|lead|^---$|^---$|before merge. Dispatched by /fc-build-or-fix; for ad-hoc review use /fc-review.'
)
# label|doc|replaced wording that must stay absent from the whole document
t70_stale=(
  'bof-one-finding|bof|One finding, not a list.'
  'bof-selected-overrides|bof|<selected overrides>'
  'bof-route-with-classifier|bof|route that need with the classifier below'
  'qa-code-one-only|qacode|Finding (one only'
  'qa-code-one-finding|qacode|One finding. No strengths section'
  'qa-spec-one-only|qaspec|Finding (one only'
  'qa-spec-save-for-later|qaspec|save the rest for follow-up'
  'review-top-five|review|Cap the report at the top'
  'review-dropped-count|review|how many you dropped'
  'research-worker-cap|research|Cap 400 words'
  'research-synthesis-cap|research|≤600 words'
  'research-models-list|research|models: <list>'
  'brainstorm-word-cap|brainstorm|≤300 words'
  'complex-selected-aliases|complex|exact selected aliases'
  'complex-history|complex|for two versions and five reviewers'
  'meta-history|meta|An earlier version named only two files'
  'grill-booster|grill|Interview the user relentlessly'
  'lead-booster|lead|Thorough but pragmatic'
  'architect-test-catalog|architect|UI → component tests'
  'pm-orchestrates|pm|and orchestrates the pipeline.'
)
t70_contract() { # root holding the t70_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t70_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t70_doc_$doc"
    section=$(sed -n "/$from/,/$to/p" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  for entry in "${t70_stale[@]}"; do
    IFS='|' read -r label doc text <<< "$entry"
    path="t70_doc_$doc"
    grep -qF -- "$text" "$1/${!path}" 2>/dev/null && errors="$errors stale:$label"
  done
  printf '%s\n' "$errors"
}
t70_out=$(t70_contract .)
t70_err="$t70_err$t70_out"
if [ -z "$t70_err" ]; then
  t70_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t70_mut")
  for t70_doc in "${t70_docs[@]}"; do
    t70_path="t70_doc_$t70_doc"
    mkdir -p "$t70_mut/$(dirname "${!t70_path}")" && cp "${!t70_path}" "$t70_mut/${!t70_path}"
  done
  for t70_entry in "${t70_rules[@]}"; do
    IFS='|' read -r t70_label t70_doc t70_from t70_to t70_text <<< "$t70_entry"
    t70_path="t70_doc_$t70_doc"
    t70_orig=$(cat "${!t70_path}")
    printf '%s\n' "${t70_orig/"$t70_text"/}" > "$t70_mut/${!t70_path}"
    t70_mut_out=$(t70_contract "$t70_mut")
    cp "${!t70_path}" "$t70_mut/${!t70_path}"
    if [ "$t70_mut_out" = " $t70_label" ]; then
      ok "T70 removal mutation: $t70_label rejected by its own check"
    else
      bad "T70 removal mutation: $t70_label" "got '${t70_mut_out:-<empty>}', want ' $t70_label'"
    fi
  done
fi
[ -z "$t70_err" ] && ok "T70 static contract alarm: v5.2.1 prompt-audit clauses pinned, replaced wording absent" \
                   || bad "T70 prompt-audit contract" "missing:$t70_err"

# ------------------------------------------------------ installer helpers
# Scratch space for installer runs. PowerShell runs with an emptied PATH, so a
# Git Bash on the machine cannot silently replace the native engine. A strict
# profile proves the current installer works under the user's strict mode.
installer_root=$(mktemp -d)
CLEANUP_PATHS+=("$installer_root")
installer_repo=$(pwd)
installer_bash=$(command -v bash)
PWSH_BIN="${PWSH:-$(command -v pwsh 2>/dev/null || true)}"
if [ -n "$PWSH_BIN" ] && [ -x "$PWSH_BIN" ]; then
  PWSH_BIN="$(cd "$(dirname "$PWSH_BIN")" && pwd)/$(basename "$PWSH_BIN")"
fi
mkdir -p "$installer_root/home/.config/powershell" "$installer_root/empty-path"
printf 'Set-StrictMode -Version Latest\n' > "$installer_root/home/.config/powershell/Microsoft.PowerShell_profile.ps1"
INSTALLERS=(sh)
if [ -n "$PWSH_BIN" ] && [ -x "$PWSH_BIN" ]; then
  INSTALLERS+=(ps1)
fi
if command -v sha256sum >/dev/null 2>&1; then
  installer_hash=(sha256sum)
else
  installer_hash=(shasum -a 256)
fi
installer_result() {
  [ -z "$case_err" ] && ok "$1" || bad "$1" "issues:$case_err"
}

# ---------------------------------------------------------------- T42
# Query the real index, not a hand-picked file or a grep of .gitattributes.
case_err=""
count=0
while IFS= read -r -d '' tracked; do
  IFS= read -r -d '' attribute
  IFS= read -r -d '' value
  count=$((count + 1))
  [ "$attribute:$value" = 'eol:lf' ] || case_err="$case_err $tracked:$value"
done < <(git ls-files -z | git check-attr -z --stdin eol)
[ "$count" -gt 0 ] || case_err="$case_err no-tracked-files"
installer_result "T42 every tracked file has the LF checkout attribute"

# ---------------------------------------------------------------- T43
# Frozen provenance comes from what tagged installers WROTE, not current source
# files or hand-maintained hashes. Both historical engines contribute, with CR
# stripped exactly as the ownership classifier does. Do not update the table
# during the test: a difference must fail, never bless itself.
case_err=""
t43_root="$installer_root/published"
mkdir -p "$t43_root"
: > "$t43_root/entries"
for tag in v3.1 v4.0 v5.0.0 v5.0.1 v5.1.0; do
  archive="$t43_root/$tag/source"
  mkdir -p "$archive"
  if ! git archive "$tag" | tar -x -C "$archive"; then
    case_err="$case_err $tag:archive-failed"; continue
  fi
  for engine in "${INSTALLERS[@]}"; do
    p="$t43_root/$tag/$engine/prefix"
    home="$t43_root/$tag/$engine/home"
    mkdir -p "$p" "$home"
    if [ "$engine" = sh ]; then
      HOME="$home" "$installer_bash" "$archive/install.sh" --prefix "$p" > "$t43_root/run.log" 2>&1
    else
      env -i HOME="$home" PATH="$installer_root/empty-path" \
        POWERSHELL_TELEMETRY_OPTOUT=1 POWERSHELL_UPDATECHECK=Off \
        "$PWSH_BIN" -NoProfile -NonInteractive -File "$archive/install.ps1" -Prefix "$p" > "$t43_root/run.log" 2>&1
    fi
    rc=$?
    if [ "$rc" -ne 0 ]; then case_err="$case_err $tag/$engine:exit-$rc"; continue; fi
    while IFS= read -r rel; do
      hash=$(tr -d '\r' < "$p/$rel" | "${installer_hash[@]}" | cut -d' ' -f1)
      printf '%s  %s\n' "$hash" "$rel" >> "$t43_root/entries"
    done < <(cd "$p" && find . -type f -print | sed 's|^\./||' | LC_ALL=C sort)
  done
done
LC_ALL=C sort -u -k2,2 -k1,1 "$t43_root/entries" > "$t43_root/regenerated.sha256"
count=$(wc -l < "$t43_root/regenerated.sha256" | tr -d ' ')
paths=$(cut -d' ' -f3- "$t43_root/regenerated.sha256" | LC_ALL=C sort -u | wc -l | tr -d ' ')
[ "$count/$paths" = '41/23' ] || case_err="$case_err regenerated=$count-entries/$paths-paths(want-41/23)"
if [ ! -f published.sha256 ]; then
  case_err="$case_err published.sha256-missing"
elif ! cmp -s published.sha256 "$t43_root/regenerated.sha256"; then
  case_err="$case_err published.sha256-differs-from-tagged-installs"
fi
installer_result "T43 published.sha256 exactly matches v3.1-v5.1.0 installer output"
[ "${#INSTALLERS[@]}" -eq 2 ] || skip "T43 historical PowerShell fallback hashes (pwsh unavailable; set PWSH)"

# ---------------------------------------------------------------- T53
# fc-update drives each CLI's own plugin commands; it never copies files and
# never deletes anything. Pin each command and rule as a literal sentence in
# its Flow; removing any one must fail with its own label.
t53_labels=(
  only-where-installed claude-update copilot-update version-reported
  legacy-reported user-migrates reload errors-stop
)
t53_rules=(
  'Run `claude plugin list --json` and `copilot plugin list --json` for each CLI on PATH; update only where `feature-crew` is installed.'
  'Claude Code: run `claude plugin marketplace update feature-crew`, then `claude plugin update feature-crew@feature-crew`.'
  'Copilot CLI: run `copilot plugin marketplace update feature-crew`, then `copilot plugin update feature-crew@feature-crew`.'
  'List the plugins again and report the installed version for each CLI.'
  'Run `./install.sh --check` from a Feature-Crew clone; it only reads and reports any old script install, which shadows the plugin.'
  'If it reports old files, tell the user to run `./install.sh --dry-run`, then `./install.sh`, themselves; this skill never runs them.'
  'Remind the user to start a new session, or run `/reload-plugins` in Claude Code.'
  'Any error stops the flow; report the command and its output.'
)
t53_contract() { # SKILL.md text
  local flow i errors=""
  flow=$(printf '%s\n' "$1" | sed -n '/^## Flow$/,/^## /p')
  for ((i=0; i<${#t53_rules[@]}; i++)); do
    case "$flow" in
      *"${t53_rules[$i]}"*) ;;
      *) errors="$errors ${t53_labels[$i]}" ;;
    esac
  done
  printf '%s\n' "$errors"
}
case_err=""
s=skills/fc-update/SKILL.md
t53_text=$(cat "$s")
t53_out=$(t53_contract "$t53_text")
case_err="$case_err$t53_out"
# The copy installer's flow is gone; a leftover step would run removed flags.
grep -qE -- '--force|--verify|git pull' "$s" && case_err="$case_err copy-installer-flow-returned"
# fc-update never deletes; the migration installer does, so only the user runs it.
grep -qE '(^|[0-9]\. )(Run|run) `\./install\.sh( --dry-run)?`' "$s" && case_err="$case_err fc-update-runs-installer"
count=$(wc -l < "$s" | tr -d ' ')
[ "$count" -le 40 ] || case_err="$case_err fc-update-lines=$count(want-<=40)"
if [ -z "$t53_out" ]; then
  for ((t53_i=0; t53_i<${#t53_rules[@]}; t53_i++)); do
    t53_mut_out=$(t53_contract "${t53_text/"${t53_rules[$t53_i]}"/}")
    if [ "$t53_mut_out" = " ${t53_labels[$t53_i]}" ]; then
      ok "T53 removal mutation: ${t53_labels[$t53_i]} rejected by its own check"
    else
      bad "T53 removal mutation: ${t53_labels[$t53_i]}" "got '${t53_mut_out:-<empty>}', want ' ${t53_labels[$t53_i]}'"
    fi
  done
fi
installer_result "T53 fc-update updates through each CLI's plugin commands and only reports old files"

# ---------------------------------------------------------------- T54
case_err=""
t54_install=$(sed -n '/^## Install$/,/^## /p' wiki/Usage.md)
for t54_cmd in 'claude plugin marketplace add D0n9X1n/feature-crew' 'claude plugin install feature-crew@feature-crew' \
    'copilot plugin marketplace add D0n9X1n/feature-crew' 'copilot plugin install feature-crew@feature-crew'; do
  case "$t54_install" in *"$t54_cmd"*) ;; *) case_err="$case_err usage-install-missing:${t54_cmd// /_}" ;; esac
  grep -qF "$t54_cmd" README.md || case_err="$case_err readme-missing:${t54_cmd// /_}"
done
sed -n '/^## Updating$/,/^## /p' wiki/Usage.md | grep -qF '/fc-update' || case_err="$case_err update-section-does-not-name-fc-update"
t54_heads=$(grep -E '^#{1,6} ' README.md | sed '1s/^# <img [^>]*> /# /' | tr '\n' '|')
[ "$t54_heads" = "# Feature-Crew|## Quick start|## Features|" ] || case_err="$case_err README-headings=$t54_heads"
count=$(wc -l < README.md | tr -d ' ')
[ "$count" -le 40 ] || case_err="$case_err README-lines=$count(want<=40)"
grep -qF 'https://github.com/D0n9X1n/feature-crew/wiki' README.md || case_err="$case_err README-no-wiki-link"
t54_stale=$(grep -nE '`--force`|`--verify`|feature-crew\.sha256|install manifest|Copy agents|adding frontmatter|复制代理|check, force, verify|hash manifest|clean.prefix|check、force、verify|哈希清单|干净前缀' wiki/*.md | head -3 | tr '\n' ' ')
[ -z "$t54_stale" ] || case_err="$case_err wiki-describes-copy-installer:$t54_stale"
installer_result "T54 README and wiki Usage install through each CLI's plugin commands; README keeps only an introduction, quick start, and features"

# ---------------------------------------------------------------- T58
# Parse the workflow graph: a Linux-only suite in release.yml cannot substantiate
# Windows validation. The release must need the reusable full test workflow and
# build its validation list from the jobs of this run, not static claims.
if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import yaml' >/dev/null 2>&1; then
  skip "T58 release workflow gate (PyYAML unavailable)"
else
  if t58_out=$(python3 - <<'PY'
import pathlib, sys, yaml

test = yaml.safe_load(pathlib.Path('.github/workflows/test.yml').read_text())
release_text = pathlib.Path('.github/workflows/release.yml').read_text()
release = yaml.safe_load(release_text)
errors = []
def require(condition, message):
    if not condition:
        errors.append(message)

# PyYAML's YAML 1.1 resolver may interpret the key `on` as boolean True.
triggers = test.get('on', test.get(True, {}))
require(isinstance(triggers, dict) and {'workflow_call', 'push', 'pull_request'} <= set(triggers),
        'test-missing-reusable-or-existing-trigger')
require(release.get('permissions') == {'contents': 'read'}, 'release-default-permissions-not-read-only')
jobs = release.get('jobs', {})
reusable = {name for name, job in jobs.items() if job.get('uses') == './.github/workflows/test.yml'}
require(bool(reusable), 'release-does-not-call-test-workflow')
publish = jobs.get('release', {})
require(publish.get('name') == 'release', 'publishing-job-must-be-named-release')
needs = publish.get('needs', [])
if isinstance(needs, str):
    needs = [needs]
require(bool(reusable.intersection(needs)), 'release-does-not-need-full-tests')
require(publish.get('permissions') == {'contents': 'write', 'actions': 'read'},
        'publishing-permissions-must-be-contents-write-actions-read')
steps = [step for job in jobs.values() for step in job.get('steps', [])]
scripts = '\n'.join(str(step.get('run', '')) for step in steps)
require('tests/framework_test.sh' not in scripts, 'release-runs-its-own-suite')
require(not any('pyyaml' in str(step).lower() for step in steps), 'release-installs-its-own-PyYAML')
require('executed on Windows' not in release_text, 'release-claims-static-Windows-validation')
require(any('gh api' in str(step.get('run', '')) and
            'actions/runs/$GITHUB_RUN_ID/jobs' in str(step.get('run', '')) and
            step.get('env', {}).get('GH_TOKEN') == '${{ github.token }}' for step in steps),
        'release-missing-authenticated-current-run-jobs-query')
require('git fetch origin main' in scripts and
        'git merge-base --is-ancestor "$GITHUB_SHA" origin/main' in scripts,
        'release-missing-tag-on-main-gate')
require('release-notes.md' in scripts and
        all(heading in scripts for heading in ('## feature-crew ', '### Commits', '### Contents', '### Validation', '### Install')),
        'release-missing-generated-body-structure')
require(any('gh release create' in str(step.get('run', '')) and
            '--verify-tag' in str(step.get('run', '')) and
            '--notes-file release-notes.md' in str(step.get('run', '')) for step in steps),
        'release-missing-verified-tag-publication')
print(' '.join(errors))
sys.exit(bool(errors))
PY
  ); then
    ok "T58 release needs the full reusable test workflow and reports this run's validation"
  else
    bad "T58 release workflow gate" "issues:$t58_out"
  fi
fi

# ---------------------------------------------------------------- T64
# fc-ship (#39) finishes a PR: the main agent watches CI in the background with
# one tested watcher (v6.12.0; its outcomes are T93), reads the outcome when the
# watch exits, and merges only a head that contains the base tip. T9 and T13 are replayed on scratch copies so
# fc-ship cannot slip past either. As in T55, every section-scoped literal has
# a removal mutation that must trip exactly its own label. The behavior half
# runs the documented merge commands against a gh stand-in and a scratch origin,
# so dropping a flag or the eligibility check fails here.
t64_root=$(mktemp -d)
CLEANUP_PATHS+=("$t64_root")
mkdir -p "$t64_root/bin" "$t64_root/home"
t64_ship=skills/fc-ship/SKILL.md

# T9 replay: an untouched scratch copy passes; removing either clause from the
# fc-ship description is reported for fc-ship alone. A no-op mutation is a
# setup failure, not a rejection.
case_err=""
mkdir -p "$t64_root/skills" && cp -R skills/. "$t64_root/skills/"
t64_got=$(t9_contract "$t64_root/skills")
[ -z "$t64_got" ] || case_err="$case_err control:$t64_got"
t64_edits=('/^description:/s/ Use when [^.]*\.//' '/^description:/s/ Do NOT use for.*$//')
t64_wants=(' fc-ship:no-use-when' ' fc-ship:no-anti-trigger')
for t64_i in 0 1; do
  if [ ! -f "$t64_ship" ] || ! sed "${t64_edits[$t64_i]}" "$t64_ship" > "$t64_root/skills/fc-ship/SKILL.md" \
     || cmp -s "$t64_ship" "$t64_root/skills/fc-ship/SKILL.md"; then
    case_err="$case_err mutation-$t64_i-not-applied"; continue
  fi
  t64_got=$(t9_contract "$t64_root/skills")
  [ "$t64_got" = "${t64_wants[$t64_i]}" ] || case_err="$case_err mutation-$t64_i:got'$t64_got'"
done
installer_result "T64 T9 rejects fc-ship scratch copies missing Use when or Do NOT use for"

# Static contract: each approved clause, scoped to its own section.
t64_words=(zero one two three four five six seven eight nine ten eleven twelve)
t64_count_word=${t64_words[${#SKILL_NAMES[@]}]:-${#SKILL_NAMES[@]}}
t64_labels=(
  auth-separate auth-one-question
  watch-record-head watch-main-agent-background watch-default-trigger watch-limits
  outcome-read outcome-retry-limit
  failure-log-evidence failure-callback-route failure-resume-new-head
  merge-reverify merge-base-tip merge-push-feature-only merge-rebase-rerun merge-conflict-rereview merge-pinned
  merge-confirm-tree merge-mismatch-stops
  release-only-approved release-tag-last-watch
  cleanup-mandatory cleanup-handoff
  build-or-fix-hands-off readme-direct-command readme-skill-count banner-sh banner-ps1
)
t64_sections=(auth auth watch watch watch watch outcome outcome
  failure failure failure merge merge merge merge merge merge merge merge release release
  cleanup cleanup standard commands layout sh ps1)
t64_rules=(
  'Commit, push, PR, merge, and tag/publish are separate authorizations; none implies another.'
  'Ask for every missing approval in one question up front, then do only what is approved.'
  'After each push, record the head SHA.'
  'The main agent itself — never a subagent, because a background task notifies whoever started it — starts one background watch on the recorded head, `bash <scripts>/ci-watch.sh --pr <pr> --head <sha> --expect <file>`, and keeps working meanwhile.'
  'write `<file>:<event>` for a trigger other than `pull_request`, or use `--expect none`.'
  'The watch waits through network errors and reruns only jobs that never got a runner, for 8 hours.'
  'Read the `outcome:`, `check:`, and `next:` lines.'
  'For `retry-limit`, pass on the command that continues without this session.'
  'Fetch `gh run view <id> --log-failed`, taking the run id from the failed check link.'
  'Return head, run, and log evidence to the calling flow, which routes it to `/fc-debug` and fixes under its own gates; invoked directly, fc-ship routes it itself.'
  'After a fix, shipping resumes only on a new, verified head.'
  'Right before the irreversible step, re-verify head, gates, and approval.'
  'Run `git fetch origin <base>` and require the PR head to contain the current base tip: `git merge-base --is-ancestor origin/<base> <head>`.'
  'If the base advanced: rebase and push only the feature branch with `git push --force-with-lease=<branch>:<old-head> origin <branch>` (fc-ship never pushes the base)'
  'rerun the full suite and CI on the new head, and compare with `git range-diff origin/<base> <old-head> <head>`.'
  'Parts changed by conflict resolution get a cross-family re-review (selector in `/fc-build-or-fix`).'
  'Then run `gh pr merge <pr> <method> --match-head-commit <sha>` with no bypass (`--admin`, `--auto`) and no `--delete-branch`.'
  'Confirm the merge through PR metadata (`gh pr view <pr> --json state,mergeCommit`; `state` is `MERGED`), fetch the base, and verify the merged tree equals the head tree: `git diff --quiet <head> <merge-commit>`.'
  'If it still differs: stop and report; the goal is unfinished, so do not clean up.'
  'Release only when approved:'
  'tag the verified base commit, push the tag last, watch the release run in the background (`bash <scripts>/ci-watch.sh --ref <tag> --head <merge-commit> --expect <file>`), and verify the published body.'
  'Cleanup is mandatory when shipping ends.'
  'Once the goal is achieved, finish with `/fc-clean`; until then, keep the receipts.'
  '9. Commit only when authorized; use a feature branch, then continue with `/fc-ship`.'
  '`/fc-ship`'
  "# ${t64_count_word} skills"
  '/fc-ship'
  '/fc-ship'
)
t64_contract() { # fc-ship, build-or-fix, wiki Usage and Development-and-Release, install.sh, install.ps1 text
  local auth watch outcome failure merge release clean standard commands layout sh ps1
  local i section="" errors=""
  auth=$(printf '%s\n' "$1" | sed -n '/^## 1 — Authorize/,/^## /p')
  watch=$(printf '%s\n' "$1" | sed -n '/^## 3 — Watch CI/,/^## /p')
  outcome=$(printf '%s\n' "$1" | sed -n '/^## 4 — Read the outcome/,/^## /p')
  failure=$(printf '%s\n' "$1" | sed -n '/^## 5 — Failure/,/^## /p')
  merge=$(printf '%s\n' "$1" | sed -n '/^## 6 — Merge/,/^## /p')
  release=$(printf '%s\n' "$1" | sed -n '/^## 7 — Release/,/^## /p')
  clean=$(printf '%s\n' "$1" | sed -n '/^## 8 — Clean up/,/^## /p')
  standard=$(printf '%s\n' "$2" | sed -n '/^### Standard/,/^### /p')
  commands=$(printf '%s\n' "$3" | sed -n '/^## Describe the need/,/^## /p')
  layout=$(printf '%s\n' "$3" | sed -n '/^## Layout/,/^## /p')
  sh=$(printf '%s\n' "$4" | sed -n '/Available: \/fc-/,/delegate to an fc-/p')
  ps1=$(printf '%s\n' "$5" | sed -n '/Available: \/fc-/,/delegate to an fc-/p')
  for ((i=0; i<${#t64_rules[@]}; i++)); do
    case "${t64_sections[$i]}" in
      auth) section="$auth" ;;
      watch) section="$watch" ;;
      outcome) section="$outcome" ;;
      failure) section="$failure" ;;
      merge) section="$merge" ;;
      release) section="$release" ;;
      cleanup) section="$clean" ;;
      standard) section="$standard" ;;
      commands) section="$commands" ;;
      layout) section="$layout" ;;
      sh) section="$sh" ;;
      ps1) section="$ps1" ;;
    esac
    case "$section" in *"${t64_rules[$i]}"*) ;; *) errors="$errors ${t64_labels[$i]}" ;; esac
  done
  printf '%s\n' "$errors"
}
t64_ship_text=$(cat "$t64_ship" 2>/dev/null)
t64_build_text=$(cat skills/fc-build-or-fix/SKILL.md)
t64_readme_text=$(cat wiki/Usage.md wiki/Development-and-Release.md 2>/dev/null)
t64_sh_text=$(cat install.sh)
t64_ps1_text=$(cat install.ps1)
t64_contract_out=$(t64_contract "$t64_ship_text" "$t64_build_text" "$t64_readme_text" "$t64_sh_text" "$t64_ps1_text")
if [ -z "$t64_contract_out" ]; then
  for ((t64_i=0; t64_i<${#t64_rules[@]}; t64_i++)); do
    t64_rule="${t64_rules[$t64_i]}"
    t64_m1="$t64_ship_text"; t64_m2="$t64_build_text"; t64_m3="$t64_readme_text"
    t64_m4="$t64_sh_text"; t64_m5="$t64_ps1_text"
    case "${t64_sections[$t64_i]}" in
      standard) t64_m2="${t64_m2/"$t64_rule"/}" ;;
      commands|layout) t64_m3="${t64_m3/"$t64_rule"/}" ;;
      sh) t64_m4="${t64_m4/"$t64_rule"/}" ;;
      ps1) t64_m5="${t64_m5/"$t64_rule"/}" ;;
      *) t64_m1="${t64_m1/"$t64_rule"/}" ;;
    esac
    t64_mut_out=$(t64_contract "$t64_m1" "$t64_m2" "$t64_m3" "$t64_m4" "$t64_m5")
    if [ "$t64_mut_out" = " ${t64_labels[$t64_i]}" ]; then
      ok "T64 removal mutation: ${t64_labels[$t64_i]} rejected by its own check"
    else
      bad "T64 removal mutation: ${t64_labels[$t64_i]}" \
        "got '${t64_mut_out:-<empty>}', want ' ${t64_labels[$t64_i]}'"
    fi
  done
fi
[ -z "$t64_contract_out" ] && ok "T64 static contract alarm: fc-ship async CI callback, verified merge, gated release, mandatory cleanup" \
                           || bad "T64 fc-ship section contract" "missing:$t64_contract_out"

# Behavior: a gh stand-in for the merge path; the watcher's outcomes are T93.
cat > "$t64_root/bin/gh" <<'STUB'
#!/usr/bin/env bash
# gh stand-in for T64; scenario files live in $T64_CASE.
set -u
c="${T64_CASE:?}"
die() { printf '%s\n' "$1" >&2; exit "${2:-1}"; }
pr_head() { git --git-dir="$c/origin.git" rev-parse refs/heads/feature; }
view() {
  local pr="" json="" f out="" merged=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --json) json="${2-}"; shift ;;
      --jq) [ "$json ${2-}" = 'body .body' ] || die 'stand-in: only the body is filtered'; cat "$c/body"; exit 0 ;;
      -*) die "unknown flag: $1" ;;
      *) pr="$1" ;;
    esac
    shift
  done
  [ "$pr" = 7 ] || die "no pull requests found for branch \"$pr\""
  [ -n "$json" ] || die 'stand-in: only --json output is modeled'
  [ -f "$c/merge-oid" ] && merged=$(cat "$c/merge-oid")
  for f in ${json//,/ }; do
    case "$f" in
      state) out="$out${out:+,}\"state\":\"$(cat "$c/pr-state")\"" ;;
      mergeCommit)
        if [ -n "$merged" ]; then out="$out${out:+,}\"mergeCommit\":{\"oid\":\"$merged\"}"
        else out="$out${out:+,}\"mergeCommit\":null"; fi ;;
      *) die "Unknown JSON field: \"$f\"" ;;
    esac
  done
  printf '{%s}\n' "$out"
}
merge() {
  local pr="" method="" match="" base head tree commit out
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --squash|--merge) method=$1 ;;
      --match-head-commit) match="${2-}"; shift ;;
      --admin|--auto|--delete-branch|-d) printf '%s\n' "$1" >> "$c/bypass" ;;
      -*) die "unknown flag: $1" ;;
      *) pr="$1" ;;
    esac
    shift
  done
  [ "$pr" = 7 ] || die "no pull requests found for branch \"$pr\""
  [ -n "$method" ] || die '--merge, --rebase, or --squash required when not running interactively'
  [ "$(cat "$c/pr-state")" = OPEN ] || die 'Pull request #7 is not open'
  head=$(pr_head)
  if [ -n "$match" ] && [ "$match" != "$head" ]; then
    die 'GraphQL: Head branch was modified. Review and try the merge again. (mergePullRequest)'
  fi
  base=$(git --git-dir="$c/origin.git" rev-parse refs/heads/main) || die 'stand-in: no base'
  out=$(git --git-dir="$c/origin.git" merge-tree --write-tree "$base" "$head") \
    || die 'Pull request #7 is not mergeable: the merge commit cannot be cleanly created.'
  read -r tree <<< "$out"
  if [ "$method" = --merge ]; then set -- -p "$base" -p "$head"; else set -- -p "$base"; fi
  commit=$(git --git-dir="$c/origin.git" commit-tree "$tree" "$@" -m 'feature (#7)') || die 'stand-in: commit failed'
  git --git-dir="$c/origin.git" update-ref refs/heads/main "$commit" "$base" || die 'stand-in: update-ref failed'
  echo MERGED > "$c/pr-state"; echo "$commit" > "$c/merge-oid"; cp "$c/body" "$c/body-at-merge"
}
case "${1-} ${2-}" in
  'pr view') shift 2; view "$@" ;;
  'pr edit') [ "${3-} ${4-} ${5-}" = '7 --body-file -' ] || die 'stand-in: only --body-file - is modeled'
    cat > "$c/body.new" && mv "$c/body.new" "$c/body" ;;
  'pr merge') shift 2; merge "$@" ;;
  'run view') [ "${4-}" = --log-failed ] && [ -f "$c/run-$3.log" ] || die 'failed to get run: HTTP 404: Not Found'; cat "$c/run-$3.log" ;;
  *) die "stand-in: unsupported gh ${*}" ;;
esac
STUB
chmod +x "$t64_root/bin/gh"
# Scratch git ignores the caller's config, hooks, and repository variables.
t64_env=(-u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY
  -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_CONFIG_PARAMETERS -u GIT_CONFIG_COUNT -u XDG_CONFIG_HOME
  HOME="$t64_root/home" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
  GIT_AUTHOR_NAME=T64 GIT_AUTHOR_EMAIL=t64@example.invalid
  GIT_COMMITTER_NAME=T64 GIT_COMMITTER_EMAIL=t64@example.invalid)
t64_git() { env "${t64_env[@]}" git "$@" 2>> "$t64_case/setup.log"; }
t64_fill() { # command template -> this scenario's values
  local c="$1"
  c=${c//'<scripts>'/scripts}; c=${c//'<session record>'/no-record}; c=${c//'<method>'/$t64_method}
  c=${c//'<pr>'/7}; c=${c//'<base>'/main}; c=${c//'<old-head>'/$t64_old}
  c=${c//'<head>'/$t64_head}; c=${c//'<sha>'/$t64_sha}
  c=${c//'<merge-commit>'/$t64_mergeoid}; c=${c//'<id>'/$t64_id}; c=${c//'<branch>'/feature}
  printf '%s\n' "$c"
}
t64_run() { # step label, wanted exit code, command template; runs in the work clone, stand-in first on PATH
  local cmd words rc=0
  cmd=$(t64_fill "$3")
  set -f; words=($cmd); set +f
  ( cd "$t64_case/work" \
    && env "${t64_env[@]}" T64_CASE="$t64_case" PATH="$t64_root/bin:$PATH" "${words[@]}" ) \
    > "$t64_case/out" 2> "$t64_case/err" || rc=$?
  t64_stdout=$(cat "$t64_case/out"); t64_stderr=$(cat "$t64_case/err")
  [ "$rc" = "$2" ] || case_err="$case_err $1:exit-$rc(want-$2)"
}
t64_commit() { # clone, file; one commit named after the file
  printf '%s\n' "$2" > "$1/$2.txt" && t64_git -C "$1" add "$2.txt" && t64_git -C "$1" commit -q -m "$2"
}
t64_setup() { # scenario name; origin has main plus PR #7 on feature
  t64_case="$t64_root/$1"; case_err=""; t64_method=--squash
  mkdir -p "$t64_case"
  echo OPEN > "$t64_case/pr-state"; printf 'What it does.\n\nCloses #1\n' > "$t64_case/body"
  t64_git init -q --bare -b main "$t64_case/origin.git" \
    && t64_git init -q -b main "$t64_case/work" \
    && t64_commit "$t64_case/work" base \
    && t64_git -C "$t64_case/work" remote add origin "$t64_case/origin.git" \
    && t64_git -C "$t64_case/work" push -q origin main \
    && t64_git -C "$t64_case/work" switch -q -c feature \
    && t64_commit "$t64_case/work" feature \
    && t64_git -C "$t64_case/work" push -q origin feature \
    && ln -s "$PWD/scripts" "$t64_case/work/scripts" && echo /scripts >> "$t64_case/work/.git/info/exclude" \
    || { case_err="setup-failed:$(tail -n 1 "$t64_case/setup.log" 2>/dev/null)"; return 1; }
  t64_head=$(t64_git -C "$t64_case/work" rev-parse HEAD); t64_sha=$t64_head; t64_old=$t64_head; t64_mergeoid=""; t64_id=""
}
t64_advance() { # somebody else moves the base
  t64_git clone -q "$t64_case/origin.git" "$t64_case/other" && t64_commit "$t64_case/other" base2 \
    && t64_git -C "$t64_case/other" push -q origin main || case_err="$case_err base-advance-failed"
}
t64_field() { # key -> string value in the last JSON view
  printf '%s\n' "$t64_stdout" | sed -n "s/.*\"$1\":\"\\([^\"]*\\)\".*/\\1/p"
}
t64_deliver() { # the documented steps from a ready head to a verified merge
  t64_run eligible 0 "$t64_cmd_eligible"
  t64_run merge 0 "$t64_cmd_merge"
  t64_run view 0 "$t64_cmd_view"
  [ "$(t64_field state)" = MERGED ] || case_err="$case_err not-merged"
  t64_mergeoid=$(t64_field oid)
  t64_run refetch 0 "$t64_cmd_fetch"
  t64_run tree-equal 0 "$t64_cmd_tree"
  [ ! -s "$t64_case/bypass" ] || case_err="$case_err bypass:$(tr '\n' ' ' < "$t64_case/bypass")"
}
t64_span() { # command prefix, required fragment -> first documented span
  grep -o '`[^`]*`' "$t64_ship" 2>/dev/null | tr -d '`' \
    | awk -v p="$1" -v s="$2" 'index($0, p) == 1 && index($0, s) { print; exit }'
}
t64_cmd_view=$(t64_span 'gh pr view <pr> ' 'state,mergeCommit')
t64_cmd_log=$(t64_span 'gh run view ' '--log-failed')
t64_cmd_fetch=$(t64_span 'git fetch ' 'origin')
t64_cmd_eligible=$(t64_span 'git merge-base ' '--is-ancestor')
t64_cmd_rangediff=$(t64_span 'git range-diff ' 'origin/')
t64_cmd_merge=$(t64_span 'gh pr merge <pr> ' '--match-head-commit')
t64_cmd_tree=$(t64_span 'git diff ' '--quiet')
t64_cmd_push=$(t64_span 'git push ' '--force-with-lease=')
t64_cmd_update=$(t64_span 'git merge origin/' '<base>')
t64_cmd_cost=$(t64_span 'bash <scripts>/cost-report.sh ' '--pr')
t64_missing=""
for t64_v in view log fetch eligible push rangediff merge tree update cost; do
  t64_n="t64_cmd_$t64_v"
  [ -n "${!t64_n}" ] || t64_missing="$t64_missing $t64_v"
done
if [ -n "$t64_missing" ]; then
  bad "T64 behavior: documented fc-ship commands" "undocumented:$t64_missing"
else
  if t64_setup failure; then
    printf '%s\n' 'build  Run tests  ##[error] expected 3 checks, got 2' > "$t64_case/run-101.log"
    t64_id=101; t64_run log 0 "$t64_cmd_log"
    case "$t64_stdout" in *'expected 3 checks, got 2'*) ;; *) case_err="$case_err no-failed-log-evidence" ;; esac
  fi
  installer_result "T64 behavior: the failed run's log is the evidence"

  # Head changed after the watch: --match-head-commit refuses the stale SHA.
  if t64_setup head-changed; then
    t64_commit "$t64_case/work" concurrent && t64_git -C "$t64_case/work" push -q origin feature || case_err="$case_err concurrent-push-failed"
    t64_run merge 1 "$t64_cmd_merge"
    case "$t64_stderr" in *'Head branch was modified'*) ;; *) case_err="$case_err stale-head-merge-not-refused" ;; esac
    t64_run view 0 "$t64_cmd_view"
    [ "$(t64_field state)" = OPEN ] || case_err="$case_err stale-head-merged"
  fi
  installer_result "T64 behavior: the pinned merge refuses a moved head"

  # Base advance: the head no longer contains the base tip, so the merge waits
  # for a rebase; the rebased head merges, the trees match, and the PR body
  # held the Cost line before the merge.
  if t64_setup base-advance; then
    t64_advance
    t64_run cost 0 "$t64_cmd_cost"
    t64_run fetch 0 "$t64_cmd_fetch"
    t64_run stale-head-contains-base 1 "$t64_cmd_eligible"
    t64_git -C "$t64_case/work" rebase -q origin/main || case_err="$case_err rebase-failed"
    t64_run push 0 "$t64_cmd_push"
    t64_head=$(t64_git -C "$t64_case/work" rev-parse HEAD); t64_sha=$t64_head
    t64_run range-diff 0 "$t64_cmd_rangediff"
    printf '%s\n' "$t64_stdout" | grep -qE '^1: +[0-9a-f]+ = 1: +[0-9a-f]+ feature$' \
      || case_err="$case_err range-diff-not-unchanged:$(printf '%s' "$t64_stdout" | tr '\n' ' ')"
    t64_deliver
    [ "$(grep -c '^Cost: .* dispatches' "$t64_case/body-at-merge")" = 1 ] && grep -qx 'Closes #1' "$t64_case/body-at-merge" \
      || case_err="$case_err merged-without-the-cost-line"
    t64_head=$t64_old; t64_run stale-tree-differs 1 "$t64_cmd_tree"
  fi
  installer_result "T64 behavior: an advanced base refuses the merge until rebased, then merges the verified tree with its cost recorded"

  # Sync PR (#129): the merge commit that brings another repository's history
  # survives an advanced base and the merge itself; a squash would drop it.
  for t64_method_case in --merge --squash; do
    t64_setup "sync$t64_method_case" || break
    t64_method=$t64_method_case
    t64_git init -q -b main "$t64_case/upstream" && t64_commit "$t64_case/upstream" upstream \
      && t64_git -C "$t64_case/work" fetch -q "$t64_case/upstream" main \
      && t64_up=$(t64_git -C "$t64_case/work" rev-parse FETCH_HEAD) \
      && t64_git -C "$t64_case/work" merge -q --allow-unrelated-histories -m 'sync upstream' "$t64_up" \
      && t64_git -C "$t64_case/work" push -q origin feature || case_err="$case_err sync-setup-failed"
    t64_advance
    t64_run fetch 0 "$t64_cmd_fetch"
    t64_run update 0 "$t64_cmd_update --no-edit"
    t64_git -C "$t64_case/work" push -q origin feature || case_err="$case_err plain-push-failed"
    t64_head=$(t64_git -C "$t64_case/work" rev-parse HEAD); t64_sha=$t64_head
    t64_deliver
    t64_kept=no; t64_git --git-dir="$t64_case/origin.git" merge-base --is-ancestor "$t64_up" main && t64_kept=yes
    case "$t64_method:$t64_kept" in
      --merge:yes) ;;
      --squash:no) ;; # control: the check above can fail
      *) case_err="$case_err $t64_method-upstream-kept-$t64_kept" ;;
    esac
    installer_result "T64 behavior: a sync PR merged with $t64_method$([ "$t64_method" = --merge ] && echo ' keeps the upstream history' || echo ' would lose it (control)')"
  done

  # Stale base: `git fetch origin <base>` refreshed the base's lease but left
  # the local base behind. Under push.default=matching an unqualified
  # --force-with-lease push would rewind the remote base to that stale tip; the
  # documented push names the feature branch and its old head, so only it moves.
  if t64_setup stale-base-push; then
    t64_git -C "$t64_case/work" config push.default matching || case_err="$case_err config-failed"
    t64_advance
    t64_base=$(t64_git --git-dir="$t64_case/origin.git" rev-parse refs/heads/main)
    t64_run fetch 0 "$t64_cmd_fetch"
    t64_git -C "$t64_case/work" rebase -q origin/main || case_err="$case_err rebase-failed"
    t64_head=$(t64_git -C "$t64_case/work" rev-parse HEAD)
    [ "$t64_head" != "$t64_old" ] || case_err="$case_err rebase-did-not-move-head"
    t64_run push 0 "$t64_cmd_push"
    t64_refs=$(t64_git --git-dir="$t64_case/origin.git" for-each-ref --format='%(refname) %(objectname)')
    [ "$t64_refs" = "refs/heads/feature $t64_head"$'\n'"refs/heads/main $t64_base" ] \
      || case_err="$case_err remote-refs:$(printf '%s' "$t64_refs" | tr '\n' ' ')"
    # Control: in this same repository the unqualified form does rewind the
    # remote base, so the assertion above is not vacuous.
    t64_git -C "$t64_case/work" push -q --force-with-lease origin || case_err="$case_err control-push-failed"
    [ "$(t64_git --git-dir="$t64_case/origin.git" rev-parse refs/heads/main)" != "$t64_base" ] \
      || case_err="$case_err control-did-not-rewind-base"
  fi
  installer_result "T64 behavior: with push.default=matching and a stale local base, the documented push moves only the feature ref"
fi

# ---------------------------------------------------------------- T73
# Feature-Crew ships as one plugin that Claude Code and Copilot CLI both read
# from .claude-plugin/. plugin.json owns the version, and a release tag must
# equal it: an unchanged version blocks the plugin cache from refreshing.
# Every shipped name keeps the fc- prefix, so a reader knows the plugin is the
# one running; agents register as feature-crew:<name>, so every dispatch names
# the qualified agent while skills keep their bare names.
if ! command -v python3 >/dev/null 2>&1; then
  skip "T73 plugin package (python3 unavailable)"
elif t73_out=$(python3 - <<'PY'
import json, os, re, pathlib
errs = []
def load(p):
    try:
        return json.loads(pathlib.Path(p).read_text())
    except Exception:
        errs.append(f"{p}:unreadable"); return {}
plugin = load(".claude-plugin/plugin.json")
market = load(".claude-plugin/marketplace.json")
if plugin.get("name") != "feature-crew": errs.append("plugin-name")
if not re.fullmatch(r"\d+\.\d+\.\d+", str(plugin.get("version", ""))): errs.append("plugin-version-not-semver")
if not (plugin.get("author") or {}).get("name"): errs.append("plugin-author")
if plugin.get("repository") != "https://github.com/D0n9X1n/feature-crew": errs.append("plugin-repository")
if plugin.get("license") != "MIT": errs.append("plugin-license")
# The directory discovers this filename even on CLI versions without an icon manifest key.
icon = pathlib.Path(".claude-plugin/icon.png")
heading = pathlib.Path("README.md").read_text(encoding="utf-8").splitlines()[0]
if heading != f'# <img src="{icon.as_posix()}" width="48" height="48" alt=""> Feature-Crew':
    errs.append("readme-heading-must-show-shipped-icon")
if not icon.is_file():
    errs.append("directory-icon-missing")
else:
    import struct
    data = icon.read_bytes()
    if not (data[:16] == b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" and data[16:24] == struct.pack(">II", 512, 512)
            and data[-12:] == bytes.fromhex("0000000049454e44ae426082") and len(data) < 2_000_000):
        errs.append("directory-icon-invalid")
for key in ("skills", "agents", "commands"):
    if key in plugin: errs.append(f"plugin-overrides-default-{key}-path")
if market.get("name") != "feature-crew": errs.append("marketplace-name")
if not (market.get("owner") or {}).get("name"): errs.append("marketplace-owner")
entries = market.get("plugins") or []
if len(entries) != 1: errs.append("marketplace-entries")
else:
    e = entries[0]
    if e.get("name") != "feature-crew": errs.append("marketplace-entry-name")
    if e.get("source") != "./": errs.append("marketplace-entry-source")
    if "version" in e: errs.append("marketplace-entry-duplicates-version")
for d in sorted(n for n in os.listdir("skills") if not n.startswith(".")):
    if not d.startswith("fc-"): errs.append(f"skill-unprefixed:{d}")
    sk = pathlib.Path("skills", d, "SKILL.md")
    if not sk.is_file(): errs.append(f"skill-no-SKILL.md:{d}"); continue
    m = re.search(r"^name: (.+)$", sk.read_text(), re.M)
    if not m or m.group(1).strip() != d: errs.append(f"skill-name-mismatch:{d}")
for f in sorted(n for n in os.listdir("agents") if not n.startswith(".")):
    if not f.startswith("fc-"): errs.append(f"agent-unprefixed:{f}")
roles = "architect|developer|qa-spec|qa-code|tech-lead|designer"
bare = re.compile(r"`fc-(%s)`" % roles)
for line in pathlib.Path("skills/fc-build-or-fix/SKILL.md").read_text().splitlines():
    if re.search(r"[Dd]ispatch", line) and bare.search(line): errs.append("bare-dispatch-in-build-or-fix")
flow = re.search(r"^## Flow\n(.*?)^## ", pathlib.Path("skills/fc-build-or-fix/reference/complex-track.md").read_text(), re.S | re.M)
if not flow or bare.search(flow.group(1)): errs.append("bare-role-in-complex-flow")
for role in roles.split("|"):
    if not flow or f"`feature-crew:fc-{role}`" not in flow.group(1): errs.append(f"complex-flow-unqualified:{role}")
if "`feature-crew:fc-qa-code`" not in pathlib.Path("skills/fc-build-or-fix/SKILL.md").read_text():
    errs.append("standard-qa-unqualified")
test_yml = pathlib.Path(".github/workflows/test.yml").read_text()
if not re.search(r"npm install -g @anthropic-ai/claude-code@\d+\.\d+\.\d+", test_yml): errs.append("ci-claude-cli-not-pinned")
if "claude plugin validate . --strict" not in test_yml: errs.append("ci-no-plugin-validate")
release = pathlib.Path(".github/workflows/release.yml").read_text()
if 'scripts/check-release-version.sh "$GITHUB_REF_NAME"' not in release: errs.append("release-no-version-check")
print(" ".join(errs))
PY
) && [ -z "$t73_out" ]; then
  ok "T73 one feature-crew plugin with its marketplace, fc- names, qualified agent dispatch, CI validate"
else
  bad "T73 plugin package" "issues:${t73_out:-python-failed}"
fi
case_err=""
t73_version=$(python3 -c 'import json;print(json.load(open(".claude-plugin/plugin.json"))["version"])' 2>/dev/null)
if [ -z "$t73_version" ]; then
  case_err="$case_err no-version"
else
  bash scripts/check-release-version.sh "v$t73_version" >/dev/null 2>&1 || case_err="$case_err matching-tag-rejected"
  bash scripts/check-release-version.sh "v0.0.0-not-$t73_version" >/dev/null 2>&1 && case_err="$case_err mismatched-tag-accepted"
  bash scripts/check-release-version.sh "$t73_version" >/dev/null 2>&1 && case_err="$case_err tag-without-v-accepted"
fi
installer_result "T73 release version check accepts only v + plugin.json version"

# A valid producer JSON round trip is not proof that the existing reader accepts it.
# Use a private fixture: the same real CLI, path and tag fail before the repair and pass after it.
t73_replay() (
  set -eu
  root="$scratch_root/contract-replay"
  mkdir -p "$root/scripts" "$root/.claude-plugin"
  cp scripts/check-release-version.sh "$root/scripts/"
  cd "$root"
  printf '%s\n' '{"release_version":"1.0.0"}' > .claude-plugin/plugin.json
  python3 -c 'import json; d=json.load(open(".claude-plugin/plugin.json")); assert json.loads(json.dumps(d))["release_version"] == "1.0.0"' || exit 1
  invocation=(bash scripts/check-release-version.sh v1.0.0)
  if "${invocation[@]}" > before.log 2>&1; then exit 1; fi
  grep -Fq "KeyError: 'version'" before.log || exit 1
  printf '%s\n' '{"version":"1.0.0"}' > .claude-plugin/plugin.json
  "${invocation[@]}" > after.log 2>&1 || exit 1
  grep -Fxq 'release tag v1.0.0 matches plugin.json version 1.0.0' after.log
)
if t73_replay; then ok "T73 original CLI replay: producer round trip green, real consumer rejects renamed field then accepts repair";
else bad "T73 original CLI replay" "expected the same reader invocation to distinguish a renamed field from the compatible repair"; fi

# ---------------------------------------------------------------- T74
# On Copilot CLI the gate reads ~/.copilot/session-state/<session>/events.jsonl.
# Run the script the reference names against fixtures: it must list every model
# that answered one dispatch, expose any task or skill call made inside it, and
# never pick up another dispatch's events.
case_err=""
t74_doc=skills/fc-build-or-fix/reference/gate-provenance.md
t74_section=$(sed -n '/^## Copilot CLI record$/,/^## /p' "$t74_doc")
for t74_phrase in '~/.copilot/session-state/<session>/events.jsonl' 'GATE UNSATISFIED' 'totalTokens' '`model`' \
    'A missing or unreadable file' 'no `subagent.completed` event for the dispatch' 'an `UNKNOWN` model'; do
  case "$t74_section" in *"$t74_phrase"*) ;; *) case_err="$case_err missing-phrase:$t74_phrase" ;; esac
done
t74_v=scripts/verify-review.sh
if ! command -v python3 >/dev/null 2>&1; then
  skip "T74 Copilot record checks (python3 unavailable)"
else
  t74_dir=$(mktemp -d); CLEANUP_PATHS+=("$t74_dir")
  ev() { printf '%s\n' "$1" >> "$t74_dir/$2"; }
  for f in clean fallback delegated unknown incomplete; do
    ev '{"type":"tool.execution_start","data":{"toolCallId":"call_R","toolName":"task","model":"claude-opus-5.5"}}' "$f"
    ev '{"type":"subagent.started","data":{"toolCallId":"call_R","agentName":"feature-crew:fc-qa-code","model":"gpt-6-astra"}}' "$f"
    ev '{"type":"assistant.message","data":{"parentToolCallId":"call_R","model":"gpt-6-astra"}}' "$f"
    ev '{"type":"assistant.message","data":{"model":"claude-opus-5.5"}}' "$f"
    ev '{"type":"subagent.started","data":{"toolCallId":"call_OTHER","agentName":"general-purpose","model":"claude-sonnet-5"}}' "$f"
    ev '{"type":"tool.execution_start","data":{"toolCallId":"call_X","toolName":"task","parentToolCallId":"call_OTHER"}}' "$f"
  done
  ev '{"type":"assistant.message","data":{"parentToolCallId":"call_R","model":"claude-haiku-4.5"}}' fallback
  ev '{"type":"tool.execution_start","data":{"toolCallId":"call_N","toolName":"task","parentToolCallId":"call_R"}}' delegated
  ev '{"type":"tool.execution_start","data":{"toolCallId":"call_S","toolName":"skill","parentToolCallId":"call_R"}}' delegated
  ev '{"type":"assistant.message","data":{"parentToolCallId":"call_R"}}' unknown
  for f in clean fallback delegated unknown; do
    ev '{"type":"subagent.completed","data":{"toolCallId":"call_R","model":"gpt-6-astra","totalTokens":1200}}' "$f"
  done
  t74_run() { # wanted report fragment, wanted last line, fixture
    local out
    mkdir -p "$t74_dir/s-$3"; [ ! -f "$t74_dir/$3" ] || cp "$t74_dir/$3" "$t74_dir/s-$3/events.jsonl"
    out=$(bash "$t74_v" "$t74_dir/s-$3" --call call_R --author-family claude-opus 2>&1)
    case "$out" in *"$1"*"$2") ;; *) case_err="$case_err $3:'$(printf '%s' "$out" | tr '\n' ' ')'" ;; esac
  }
  t74_run 'models: gpt-6-astra
' PASS clean
  t74_run 'models: gpt-6-astra, claude-haiku-4.5' PASS fallback
  t74_run 'forbidden calls: task, skill' 'GATE UNSATISFIED: forbidden call: task, skill' delegated
  t74_run UNKNOWN 'GATE UNSATISFIED: unknown model' unknown
  t74_run 'models: gpt-6-astra' 'GATE UNSATISFIED: the review did not finish' incomplete
  t74_run 'GATE UNSATISFIED: unreadable record' '' missing
fi
installer_result "T74 the Copilot record check lists every model of one dispatch, exposes nested task or skill calls, and fails closed"

# ---------------------------------------------------------------- T76
# The installers install the plugin through each CLI found on PATH, then
# remove the old script install: every fc-era path even when edited (the
# user's decision; edited copies would shadow the plugin's bare skill names),
# and pre-fc files only when published.sha256 proves them ours. Stub CLIs
# record every call and keep marketplace/plugin state in files, so no real CLI
# or network is touched. Both engines must print the same lines.
t76_root="$installer_root/t76"
mkdir -p "$t76_root/stub"
cp tests/stub-cli "$t76_root/stub/cli"
chmod +x "$t76_root/stub/cli"
t76_run() { # engine, clis(both|claude|none), prefix, flags...
  local engine="$1" clis="$2" prefix="$3" bin="$t76_root/bin-$2"; shift 3
  if [ ! -d "$bin" ]; then
    mkdir -p "$bin"
    case "$clis" in both) cp "$t76_root/stub/cli" "$bin/claude"; cp "$t76_root/stub/cli" "$bin/copilot" ;;
      claude) cp "$t76_root/stub/cli" "$bin/claude" ;; esac
  fi
  if [ "$engine" = sh ]; then
    env -i HOME="$installer_root/home" PATH="$bin:/usr/bin:/bin" FC_STUB_STATE="$t76_state" FC_STUB_FAIL="${t76_fail:-}" FC_STUB_GHOST="${t76_ghost:-}" FC_STUB_LOCK="${t76_stub_lock:-}" FC_STUB_HIDE="${t76_stub_hide:-}" \
      "$installer_bash" "$installer_repo/install.sh" --prefix "$prefix" "$@" > "$t76_root/out" 2> "$t76_root/err"
  else
    env -i HOME="$installer_root/home" PATH="$bin" FC_STUB_STATE="$t76_state" FC_STUB_FAIL="${t76_fail:-}" FC_STUB_GHOST="${t76_ghost:-}" FC_STUB_LOCK="${t76_stub_lock:-}" FC_STUB_HIDE="${t76_stub_hide:-}" \
      POWERSHELL_TELEMETRY_OPTOUT=1 POWERSHELL_UPDATECHECK=Off \
      "$PWSH_BIN" -NonInteractive -File "$installer_repo/install.ps1" --prefix "$prefix" "$@" > "$t76_root/out" 2> "$t76_root/err"
  fi
  t76_rc=$?
  t76_out=$(sed "s#$prefix#<P>#g" "$t76_root/out")
  t76_err=$(sed "s#$prefix#<P>#g" "$t76_root/err")
  t76_calls=$(cat "$t76_state/calls" 2>/dev/null)
}
t76_seed() { # prefix: v5.3.1 then v3.1 installed by their own installers, plus edits
  local t
  if [ ! -d "$t76_root/seed" ]; then
    for t in v5.3.1 v3.1; do
      mkdir -p "$t76_root/src/$t" && git -c core.autocrlf=false archive "$t" | tar -x -C "$t76_root/src/$t" || return 1
      HOME="$installer_root/home" "$installer_bash" "$t76_root/src/$t/install.sh" --prefix "$t76_root/seed" --force \
        > "$t76_root/seed.log" 2>&1 || return 1
    done
    printf '\nMY EDIT\n' >> "$t76_root/seed/skills/fc-update/SKILL.md"
    printf 'my notes\n' > "$t76_root/seed/skills/fc-review/notes.md"
    printf '\nMY EDIT\n' >> "$t76_root/seed/agents/feature-crew/pm.md"
    printf 'my sources\n' > "$t76_root/seed/skills/research/sources.md"
    awk '{ printf "%s\r\n", $0 }' "$t76_root/seed/skills/build-or-fix/SKILL.md" > "$t76_root/crlf" \
      && mv "$t76_root/crlf" "$t76_root/seed/skills/build-or-fix/SKILL.md"
    printf 'my own agent\n' > "$t76_root/seed/agents/pm.md"
    mkdir -p "$t76_root/seed/skills/fc-mine" && printf 'mine\n' > "$t76_root/seed/skills/fc-mine/SKILL.md"
    mkdir -p "$t76_root/seed/skills/research/empty-notes"
  fi
  rm -rf "$1" && cp -R "$t76_root/seed" "$1"
}
t76_tree() { (cd "$1" 2>/dev/null && find . \( -type f -o -type l \) | LC_ALL=C sort | while IFS= read -r f; do
  printf '%s %s\n' "$("${installer_hash[@]}" < "$f" | cut -d' ' -f1)" "$f"; done); }
t76_left=$'./agents/feature-crew/pm.md\n./agents/pm.md\n./skills/fc-mine/SKILL.md\n./skills/research/sources.md'
T76_FC_AGENTS=(fc-architect fc-developer fc-pm fc-qa-code fc-qa-spec fc-tech-lead)
T76_FC_SKILLS=(fc-brainstorm fc-build-or-fix fc-debug fc-explain fc-grill-me fc-research fc-review fc-second-opinion fc-ship fc-update)
t76_removals() { # verb: removed | would remove | old file
  local v="$1" n
  for n in "${T76_FC_AGENTS[@]}"; do printf '%s: <P>/agents/%s.md\n' "$v" "$n"; done
  for n in "${T76_FC_SKILLS[@]}"; do printf '%s: <P>/skills/%s\n' "$v" "$n"; done
  printf '%s: <P>/feature-crew.sha256\n' "$v"
  for n in architect developer qa-code-reviewer qa-spec-reviewer tech-lead; do printf '%s: <P>/agents/feature-crew/%s.md\n' "$v" "$n"; done
  printf '%s: <P>/skills/build-or-fix/SKILL.md\n%s: <P>/skills/research/SKILL.md\n' "$v" "$v"
  # A folder goes only when this run empties it; check mode reports files only.
  [ "$v" = 'old file' ] || printf '%s: <P>/skills/build-or-fix\n' "$v"
}
t76_kept() { printf 'kept (not ours): <P>/agents/feature-crew/pm.md\nkept (not ours): <P>/skills/research/sources.md\n'; }
t76_sc() { [ "$1" != claude ] || printf ' --scope user'; } # Claude commands act on the user scope only
t76_steps() { # mode: fresh|rerun|dry, clis...
  local mode="$1" c; shift
  for c in "$@"; do
    case "$mode" in
      fresh) printf 'run: %s plugin marketplace add D0n9X1n/feature-crew%s\nstub: marketplace added\n' "$c" "$(t76_sc "$c")"
             printf 'run: %s plugin install feature-crew@feature-crew%s\nstub: plugin installed\n' "$c" "$(t76_sc "$c")" ;;
      rerun) printf 'run: %s plugin marketplace update feature-crew\nstub: marketplace updated\n' "$c"
             printf 'run: %s plugin update feature-crew@feature-crew%s\nstub: plugin updated\n' "$c" "$(t76_sc "$c")" ;;
      dry)   printf 'would run: %s plugin marketplace add D0n9X1n/feature-crew%s\n' "$c" "$(t76_sc "$c")"
             printf 'would run: %s plugin install feature-crew@feature-crew%s\n' "$c" "$(t76_sc "$c")" ;;
    esac
  done
}
t76_banner=$'Done. Start a new Claude Code or Copilot CLI session to load the plugin.\nDescribe your need naturally in any project; slash commands are optional.\nAvailable: /fc-build-or-fix, /fc-brainstorm, /fc-clean, /fc-debug, /fc-explain, /fc-grill-me,\n/fc-research, /fc-review, /fc-second-opinion, /fc-ship, /fc-update - or delegate to an fc-* subagent.'
t76_head() { printf 'feature-crew: plugin source D0n9X1n/feature-crew; old install at <P>\n'; }
t76_expect() { # label, want-rc, want-out
  [ "$t76_rc" = "$2" ] || case_err="$case_err $1:rc=$t76_rc(want-$2):$(printf '%s' "$t76_err" | tail -1)"
  [ "$t76_out" = "$3" ] || case_err="$case_err $1:out-differs"$'\n'"--- want"$'\n'"$3"$'\n'"--- got"$'\n'"$t76_out"$'\n'
}
for engine in "${INSTALLERS[@]}"; do
  case_err=""
  p="$t76_root/$engine/p"

  # Fresh: no old install, both CLIs present; then a rerun updates.
  t76_state="$t76_root/$engine/state-fresh"; rm -rf "$t76_state" "$p"
  t76_run "$engine" both "$p"
  t76_expect fresh 0 "$(t76_head; t76_steps fresh claude copilot; printf '%s' "$t76_banner")"
  [ "$t76_calls" = "$(printf '%s\n' 'claude plugin marketplace list --json' \
    'claude plugin list --json' \
    'claude plugin marketplace add D0n9X1n/feature-crew --scope user' \
    'claude plugin list --json' \
    'claude plugin install feature-crew@feature-crew --scope user' \
    'claude plugin list --json' \
    'copilot plugin marketplace list --json' \
    'copilot plugin list --json' \
    'copilot plugin marketplace add D0n9X1n/feature-crew' \
    'copilot plugin list --json' \
    'copilot plugin install feature-crew@feature-crew' \
    'copilot plugin list --json')" ] \
    || case_err="$case_err fresh:calls:$(printf '%s' "$t76_calls" | tr '\n' '|')"
  [ ! -e "$p" ] || case_err="$case_err fresh:created-prefix"
  [ "$(sort -u "$t76_state/cwds")" = / ] || case_err="$case_err fresh:cli-called-from:$(sort -u "$t76_state/cwds" | tr '\n' ' ')"
  t76_run "$engine" both "$p"
  t76_expect rerun 0 "$(t76_head; t76_steps rerun claude copilot; printf '%s' "$t76_banner")"

  # Migrate: install first, then remove the old install; edits to pre-fc files survive.
  t76_state="$t76_root/$engine/state-migrate"; rm -rf "$t76_state"
  t76_seed "$p" || case_err="$case_err seed-failed"
  t76_run "$engine" both "$p" --dry-run
  t76_expect dry-run 0 "$(t76_head; t76_steps dry claude copilot; t76_removals 'would remove'; t76_kept; printf 'Dry run: nothing changed.')"
  printf '%s\n' "$t76_calls" | grep -qvE ' list --json$' && case_err="$case_err dry-run:mutating-call"
  t76_dry=$(printf '%s\n' "$t76_out" | sed -n 's/^would remove: //p' | LC_ALL=C sort)
  t76_before=$(t76_tree "$p")
  t76_run "$engine" both "$p" --check
  t76_expect check-before 1 "$(t76_head; printf 'claude: feature-crew missing\ncopilot: feature-crew missing\n'; t76_removals 'old file'; t76_kept; printf 'check: action-needed')"
  [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err check:changed-tree"
  printf '%s\n' "$t76_calls" | grep -qvE ' list --json$' && case_err="$case_err check:mutating-call"
  t76_fail='copilot plugin install'
  t76_run "$engine" both "$p"
  t76_fail=''
  [ "$t76_rc" = 1 ] || case_err="$case_err cli-failure:rc=$t76_rc"
  case "$t76_err" in *'feature-crew: copilot step failed; old files left in place.'*) ;; *) case_err="$case_err cli-failure:no-message" ;; esac
  [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err cli-failure:touched-old-install"
  t76_run "$engine" both "$p"
  t76_expect migrate 0 "$(t76_head; printf 'run: claude plugin marketplace update feature-crew\nstub: marketplace updated\nrun: claude plugin update feature-crew@feature-crew --scope user\nstub: plugin updated\n'
    printf 'run: copilot plugin marketplace update feature-crew\nstub: marketplace updated\nrun: copilot plugin install feature-crew@feature-crew\nstub: plugin installed\n'
    t76_removals removed; t76_kept; printf '%s' "$t76_banner")"
  [ "$(cd "$p" && find . \( -type f -o -type l \) | LC_ALL=C sort)" = "$t76_left" ] || case_err="$case_err migrate:left=$(cd "$p" && find . -type f | LC_ALL=C sort | tr '\n' ' ')"
  [ ! -e "$p/skills/build-or-fix" ] || case_err="$case_err migrate:empty-dir-kept"
  [ -d "$p/skills/research/empty-notes" ] || case_err="$case_err migrate:removed-a-folder-it-did-not-empty"
  [ "$(printf '%s\n' "$t76_out" | sed -n 's/^removed: //p' | LC_ALL=C sort)" = "$t76_dry" ] || case_err="$case_err dry-run-and-run-remove-different-paths"
  t76_run "$engine" both "$p" --check
  t76_expect check-after 0 "$(t76_head; printf 'claude: feature-crew installed\ncopilot: feature-crew installed\n'; t76_kept; printf 'check: current')"

  # Uninstall removes the plugin from each CLI and keeps the user's files.
  t76_run "$engine" both "$p" --uninstall
  t76_expect uninstall 0 "$(printf 'feature-crew: uninstalling; old install at <P>\n'
    printf 'run: claude plugin uninstall feature-crew@feature-crew --scope user\nstub: plugin uninstalled\nrun: claude plugin marketplace remove feature-crew --scope user --json\nclaude: marketplace removed from user settings\n'
    printf 'run: copilot plugin uninstall feature-crew@feature-crew\nstub: plugin uninstalled\nrun: copilot plugin marketplace remove feature-crew\nstub: marketplace removed\n'
    t76_kept; printf 'Done. Feature-Crew is uninstalled.')"
  [ ! -e "$t76_state/claude.marketplace" ] && [ ! -e "$t76_state/copilot.plugin" ] || case_err="$case_err uninstall:state-left"
  [ "$(cd "$p" && find . -type f | LC_ALL=C sort)" = "$t76_left" ] || case_err="$case_err uninstall:touched-user-files"

  # A marketplace from another source is replaced, never silently updated.
  t76_state="$t76_root/$engine/state-stale"; rm -rf "$t76_state" "$p"; mkdir -p "$t76_state"
  for c in claude copilot; do printf 'someone/fork' > "$t76_state/$c.marketplace"; : > "$t76_state/$c.plugin"; done
  : > "$t76_state/claude.user"
  t76_run "$engine" both "$p" --check
  t76_expect stale-check 1 "$(t76_head; printf 'claude: feature-crew installed from another source\ncopilot: feature-crew installed from another source\ncheck: action-needed')"
  t76_run "$engine" both "$p"
  t76_expect stale-source 0 "$(t76_head
    printf 'run: claude plugin marketplace add D0n9X1n/feature-crew --scope user\nstub: marketplace added\nrun: claude plugin update feature-crew@feature-crew --scope user\nstub: plugin updated\n'
    printf 'run: copilot plugin uninstall feature-crew@feature-crew\nstub: plugin uninstalled\nrun: copilot plugin marketplace remove feature-crew\nstub: marketplace removed\n'
    printf 'run: copilot plugin marketplace add D0n9X1n/feature-crew\nstub: marketplace added\nrun: copilot plugin install feature-crew@feature-crew\nstub: plugin installed\n'
    printf '%s' "$t76_banner")"
  [ "$(cat "$t76_state/claude.marketplace" 2>/dev/null)" = D0n9X1n/feature-crew ] || case_err="$case_err stale-source:not-replaced"

  # A disabled plugin is enabled, and checked, before anything old goes.
  t76_state="$t76_root/$engine/state-disabled"; rm -rf "$t76_state"; mkdir -p "$t76_state"
  printf 'D0n9X1n/feature-crew' > "$t76_state/claude.marketplace"; : > "$t76_state/claude.plugin"; : > "$t76_state/claude.disabled"
  t76_seed "$p"; t76_before=$(t76_tree "$p")
  t76_fail='claude plugin enable'
  t76_run "$engine" claude "$p"
  t76_fail=''
  [ "$t76_rc" = 1 ] && [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err disabled:enable-failure-removed-old-files(rc=$t76_rc)"
  t76_run "$engine" claude "$p"
  t76_expect disabled 0 "$(t76_head; printf 'run: claude plugin marketplace update feature-crew\nstub: marketplace updated\nrun: claude plugin enable feature-crew@feature-crew --scope user\nstub: plugin enabled\nrun: claude plugin update feature-crew@feature-crew --scope user\nstub: plugin updated\n'
    t76_removals removed; t76_kept; printf '%s' "$t76_banner")"

  # Only the feature-crew marketplace's plugin counts, not a same-named one elsewhere.
  t76_state="$t76_root/$engine/state-other"; rm -rf "$t76_state" "$p"; mkdir -p "$t76_state"
  printf '  {\n    "name": "feature-crew",\n    "marketplace": "another-market",\n    "enabled": true\n  },\n' > "$t76_state/copilot.extra"
  printf 'D0n9X1n/feature-crew' > "$t76_state/copilot.marketplace"
  t76_run "$engine" both "$p" --check
  t76_expect other-check 1 "$(t76_head; printf 'claude: feature-crew missing\ncopilot: feature-crew disabled\ncheck: action-needed')"
  t76_run "$engine" both "$p"
  case "$t76_out" in *'run: copilot plugin install feature-crew@feature-crew'*) ;; *) case_err="$case_err other-market:skipped-install" ;; esac

  # A source that merely contains --source is another source: it is replaced.
  t76_state="$t76_root/$engine/state-near"; rm -rf "$t76_state" "$p"; mkdir -p "$t76_state"
  for c in claude copilot; do printf 'D0n9X1n/feature-crew-old' > "$t76_state/$c.marketplace"; done
  t76_run "$engine" both "$p"
  case "$t76_out" in *'run: claude plugin marketplace add D0n9X1n/feature-crew --scope user'*'run: copilot plugin marketplace remove feature-crew'*) ;;
    *) case_err="$case_err near-source:not-replaced" ;; esac
  for c in claude copilot; do
    [ "$(cat "$t76_state/$c.marketplace" 2>/dev/null)" = D0n9X1n/feature-crew ] || case_err="$case_err near-source:$c-kept-old-source"
  done

  # A relative local source is registered as an absolute path, so a rerun matches it.
  t76_state="$t76_root/$engine/state-relative"; rm -rf "$t76_state" "$p" "$t76_root/$engine/rel"
  mkdir -p "$t76_root/$engine/rel/src"
  pushd "$t76_root/$engine/rel" >/dev/null
  t76_run "$engine" claude "$p" --source src
  t76_run "$engine" claude "$p" --source src
  popd >/dev/null
  [ "$(cat "$t76_state/claude.marketplace" 2>/dev/null)" = "$(cd "$t76_root/$engine/rel/src" && pwd -P)" ] || case_err="$case_err relative-source:stored-$(cat "$t76_state/claude.marketplace" 2>/dev/null)"
  case "$t76_out" in *'run: claude plugin marketplace update feature-crew'*) ;; *) case_err="$case_err relative-source:rerun-not-update" ;; esac

  # A project-scoped Claude plugin does not count: the user scope is installed.
  t76_state="$t76_root/$engine/state-project"; rm -rf "$t76_state" "$p"; mkdir -p "$t76_state"
  printf 'D0n9X1n/feature-crew' > "$t76_state/claude.marketplace"
  printf '  {\n    "id": "feature-crew@feature-crew",\n    "scope": "project",\n    "enabled": true\n  },\n' > "$t76_state/claude.extra"
  t76_run "$engine" claude "$p" --check
  t76_expect project-check 1 "$(t76_head; printf 'claude: feature-crew missing\ncheck: action-needed')"
  t76_run "$engine" claude "$p"
  t76_expect project-scope 0 "$(t76_head; printf 'run: claude plugin marketplace update feature-crew\nstub: marketplace updated\nrun: claude plugin install feature-crew@feature-crew --scope user\nstub: plugin installed\n'; printf '%s' "$t76_banner")"

  # A link in an old skill folder is never followed or removed, in either engine.
  t76_state="$t76_root/$engine/state-link"; rm -rf "$t76_state"
  t76_seed "$p"
  mv "$p/skills/research/SKILL.md" "$t76_root/$engine/outside.md"
  ln -s "$t76_root/$engine/outside.md" "$p/skills/research/SKILL.md"
  t76_run "$engine" both "$p"
  [ "$t76_rc" = 0 ] || case_err="$case_err link:rc=$t76_rc"
  [ -L "$p/skills/research/SKILL.md" ] && [ -f "$t76_root/$engine/outside.md" ] || case_err="$case_err link:followed-or-removed"
  case "$t76_out" in *'research/SKILL.md'*) case_err="$case_err link:reported" ;; esac

  # Uninstall never removes a marketplace that only a project declares.
  t76_state="$t76_root/$engine/state-project-only"; rm -rf "$t76_state" "$p"; mkdir -p "$t76_state"
  printf 'D0n9X1n/feature-crew' > "$t76_state/claude.marketplace"
  printf '  {\n    "id": "feature-crew@feature-crew",\n    "scope": "project",\n    "enabled": true\n  },\n' > "$t76_state/claude.extra"
  t76_run "$engine" claude "$p" --uninstall
  t76_expect project-only-uninstall 0 "$(printf 'feature-crew: uninstalling; old install at <P>\n'
    printf 'run: claude plugin marketplace remove feature-crew --scope user --json\nclaude: marketplace not in user settings; left for other scopes\n'
    printf 'Done. Feature-Crew is uninstalled.')"
  [ -e "$t76_state/claude.marketplace" ] || case_err="$case_err project-only:removed-project-marketplace"
  printf '%s\n' "$t76_calls" | grep -qxE 'claude plugin (uninstall .*|marketplace remove feature-crew)' && case_err="$case_err project-only:unscoped-call"

  # Old files go only once the CLI lists the plugin "enabled": true.
  for t76_row in '{"id": "feature-crew@feature-crew", "scope": "user"}' '{"id": "feature-crew@feature-crew", "scope": "user", "enabled":	false}'; do
    t76_state="$t76_root/$engine/state-unproven"; rm -rf "$t76_state"; mkdir -p "$t76_state"
    printf 'D0n9X1n/feature-crew' > "$t76_state/claude.marketplace"; : > "$t76_state/claude.user"
    printf '[%s]\n' "$t76_row" > "$t76_state/claude.raw"
    t76_seed "$p"; t76_before=$(t76_tree "$p")
    t76_run "$engine" claude "$p"
    [ "$t76_rc" = 1 ] && [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err unproven-enabled:removed-old-files(rc=$t76_rc,row=$t76_row)"
  done

  # A linked agents or skills folder is never cleaned through; its fc-* entries are reported.
  t76_state="$t76_root/$engine/state-linkdir"; rm -rf "$t76_state" "$t76_root/$engine/outside"
  t76_seed "$p"; mkdir -p "$t76_root/$engine/outside"
  for d in agents skills; do mv "$p/$d" "$t76_root/$engine/outside/$d"; ln -s "$t76_root/$engine/outside/$d" "$p/$d"; done
  t76_outside=$(t76_tree "$t76_root/$engine/outside")
  t76_run "$engine" both "$p" --check
  [ "$t76_rc" = 1 ] || case_err="$case_err linkdir-check:rc=$t76_rc"
  t76_run "$engine" both "$p"
  [ "$t76_rc" = 0 ] || case_err="$case_err linkdir:rc=$t76_rc"
  [ "$(t76_tree "$t76_root/$engine/outside")" = "$t76_outside" ] || case_err="$case_err linkdir:changed-files-outside-prefix"
  [ "$(printf '%s\n' "$t76_out" | grep -E '^(removed|would remove): ')" = 'removed: <P>/feature-crew.sha256' ] || case_err="$case_err linkdir:removed-through-link"
  case "$t76_out" in *'kept (linked folder): <P>/agents/fc-pm.md'*'kept (linked folder): <P>/skills/fc-review'*) ;;
    *) case_err="$case_err linkdir:not-reported" ;; esac

  # A Copilot URL source is matched like any other, so a rerun updates it.
  t76_state="$t76_root/$engine/state-url"; rm -rf "$t76_state" "$p"
  t76_run "$engine" both "$p" --source https://example.invalid/feature-crew.git
  t76_run "$engine" both "$p" --source https://example.invalid/feature-crew.git --check
  [ "$t76_rc" = 0 ] || case_err="$case_err url-source:check-rc=$t76_rc"
  t76_run "$engine" both "$p" --source https://example.invalid/feature-crew.git
  case "$t76_out" in *'run: copilot plugin marketplace update feature-crew'*) ;; *) case_err="$case_err url-source:rerun-not-update" ;; esac

  # A linked prefix is never cleaned through, however it is spelled.
  for t76_spell in '' / /.; do
    t76_state="$t76_root/$engine/state-linkprefix"; rm -rf "$t76_state" "$p" "$t76_root/$engine/outside-p"
    t76_seed "$t76_root/$engine/outside-p"; ln -s "$t76_root/$engine/outside-p" "$p"
    t76_outside=$(t76_tree "$t76_root/$engine/outside-p")
    t76_run "$engine" both "$p$t76_spell"
    [ "$t76_rc" = 0 ] || case_err="$case_err linkprefix[$t76_spell]:rc=$t76_rc"
    [ "$(t76_tree "$t76_root/$engine/outside-p")" = "$t76_outside" ] || case_err="$case_err linkprefix[$t76_spell]:changed-files-outside-prefix"
    printf '%s\n' "$t76_out" | grep -qE '^(removed|would remove): ' && case_err="$case_err linkprefix[$t76_spell]:removed-through-link"
    case "$t76_out" in *'kept (linked folder): '*'fc-pm.md'*) ;; *) case_err="$case_err linkprefix[$t76_spell]:not-reported" ;; esac
    rm -f "$p"
  done

  # An unreadable old file or folder is an error (exit 2) before anything is removed.
  if [ "$(id -u)" != 0 ]; then
    for t76_lock in skills/research skills/research/SKILL.md skills/fc-review agents/fc-pm.md feature-crew.sha256; do
      t76_state="$t76_root/$engine/state-unreadable"; rm -rf "$t76_state"
      t76_seed "$p"; t76_before=$(t76_tree "$p")
      chmod 000 "$p/$t76_lock"
      t76_run "$engine" both "$p" --check; t76_check_rc=$t76_rc; t76_check_err=$t76_err
      t76_run "$engine" both "$p"
      chmod 755 "$p/$t76_lock"; [ -d "$p/$t76_lock" ] || chmod 644 "$p/$t76_lock"
      [ "$t76_check_rc" = 2 ] && [ "$t76_rc" = 2 ] || case_err="$case_err unreadable[$t76_lock]:rc=$t76_check_rc/$t76_rc"
      case "$t76_check_err$t76_err" in *"feature-crew: cannot read <P>/$t76_lock"*) ;; *) case_err="$case_err unreadable[$t76_lock]:no-message" ;; esac
      [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err unreadable[$t76_lock]:removed-files"
      printf '%s\n' "$t76_calls" | grep -vE ' list --json$' | grep -q . && case_err="$case_err unreadable[$t76_lock]:changed-cli-state"
    done
    # A folder whose entries cannot be removed is an error too, before anything changes.
    t76_state="$t76_root/$engine/state-unremovable"; rm -rf "$t76_state"
    t76_seed "$p"; t76_before=$(t76_tree "$p")
    chmod 555 "$p/skills/fc-review"
    t76_run "$engine" both "$p"
    chmod 755 "$p/skills/fc-review"
    [ "$t76_rc" = 2 ] || case_err="$case_err unremovable:rc=$t76_rc"
    case "$t76_err" in *'feature-crew: cannot remove <P>/skills/fc-review'*) ;; *) case_err="$case_err unremovable:no-message" ;; esac
    [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err unremovable:removed-files"
    printf '%s\n' "$t76_calls" | grep -vE ' list --json$' | grep -q . && case_err="$case_err unremovable:changed-cli-state"
  fi

  # A removal the OS refuses after the checks passed stops with exit 1, lists
  # what is left, and prints no success banner; a rerun finishes the job.
  if [ "$(id -u)" != 0 ]; then
    t76_state="$t76_root/$engine/state-refused"; rm -rf "$t76_state"
    t76_seed "$p"
    t76_stub_lock="$p/skills/fc-review"
    t76_run "$engine" both "$p"
    t76_stub_lock=''
    chmod 755 "$p/skills/fc-review"
    [ "$t76_rc" = 1 ] || case_err="$case_err refused:rc=$t76_rc"
    case "$t76_err" in *'feature-crew: not removed: <P>/skills/fc-review'*'run again'*) ;; *) case_err="$case_err refused:not-listed" ;; esac
    case "$t76_out" in *'Done.'*) case_err="$case_err refused:printed-done" ;; esac
    [ -d "$p/skills/fc-review" ] && [ ! -e "$p/agents/fc-pm.md" ] || case_err="$case_err refused:unexpected-tree"
    t76_run "$engine" both "$p"
    [ "$t76_rc" = 0 ] && [ "$(cd "$p" && find . \( -type f -o -type l \) | LC_ALL=C sort)" = "$t76_left" ] || case_err="$case_err refused:rerun-did-not-finish(rc=$t76_rc)"
    # A read failure after the run changed something is listed too, with exit 1, never 2.
    t76_state="$t76_root/$engine/state-refused-read"; rm -rf "$t76_state"
    t76_seed "$p"
    t76_stub_lock="$p/skills/fc-review"; t76_stub_hide="$p/skills/research"
    t76_run "$engine" both "$p"
    t76_stub_lock=''; t76_stub_hide=''
    chmod 755 "$p/skills/fc-review" "$p/skills/research"
    [ "$t76_rc" = 1 ] || case_err="$case_err refused-read:rc=$t76_rc"
    case "$t76_err" in *'not removed: <P>/skills/fc-review'*) ;; *) case_err="$case_err refused-read:fc-review-not-listed" ;; esac
    case "$t76_err" in *'not removed: <P>/skills/research'*'run again'*) ;; *) case_err="$case_err refused-read:research-not-listed" ;; esac
    case "$t76_out" in *'Done.'*) case_err="$case_err refused-read:printed-done" ;; esac
    t76_run "$engine" both "$p"
    [ "$t76_rc" = 0 ] && [ "$(cd "$p" && find . \( -type f -o -type l \) | LC_ALL=C sort)" = "$t76_left" ] || case_err="$case_err refused-read:rerun-did-not-finish(rc=$t76_rc)"
    # The same holds when a parent folder (agents, skills) changes mid-run.
    t76_state="$t76_root/$engine/state-refused-parent"; rm -rf "$t76_state"
    t76_seed "$p"
    t76_stub_lock="$p/agents"; t76_stub_hide="$p/skills"
    t76_run "$engine" both "$p"
    t76_stub_lock=''; t76_stub_hide=''
    chmod 755 "$p/agents" "$p/skills"
    [ "$t76_rc" = 1 ] || case_err="$case_err refused-parent:rc=$t76_rc"
    case "$t76_err" in *'not removed: <P>/skills'*) ;; *) case_err="$case_err refused-parent:skills-not-listed" ;; esac
    case "$t76_err" in *'not removed: <P>/agents/fc-pm.md'*) ;; *) case_err="$case_err refused-parent:agent-not-listed" ;; esac
    [ ! -e "$p/feature-crew.sha256" ] || case_err="$case_err refused-parent:stopped-before-the-rest"
    t76_run "$engine" both "$p"
    [ "$t76_rc" = 0 ] && [ "$(cd "$p" && find . \( -type f -o -type l \) | LC_ALL=C sort)" = "$t76_left" ] || case_err="$case_err refused-parent:rerun-did-not-finish(rc=$t76_rc)"
    # A folder above the prefix that cannot be entered makes the old install
    # unreachable, not absent: exit 2 before any change, exit 1 after one. The
    # OS decides, so a path through a link, or a prefix that is a link, behaves the same.
    for t76_lay in direct alias link; do
      t76_par="$t76_root/$engine/par"; rm -rf "$t76_par" "$t76_root/$engine/alias" "$t76_root/$engine/linkp"; mkdir -p "$t76_par/private"
      case "$t76_lay" in
        direct) t76_pp="$t76_par/old"; t76_seed "$t76_pp" ;;
        alias) ln -s "$t76_par/private" "$t76_root/$engine/alias"; t76_pp="$t76_root/$engine/alias/old"; t76_seed "$t76_pp" ;;
        link) t76_seed "$t76_par/private/old"; ln -s "$t76_par/private/old" "$t76_root/$engine/linkp"; t76_pp="$t76_root/$engine/linkp" ;;
      esac
      t76_state="$t76_root/$engine/state-ancestor"; rm -rf "$t76_state"
      t76_before=$(t76_tree "$t76_pp")
      chmod 000 "$t76_par"
      for t76_flags in '' --check --dry-run; do
        t76_run "$engine" both "$t76_pp" $t76_flags
        [ "$t76_rc" = 2 ] || case_err="$case_err ancestor-$t76_lay[$t76_flags]:rc=$t76_rc"
        case "$t76_err" in *'feature-crew: cannot read <P>'*) ;; *) case_err="$case_err ancestor-$t76_lay[$t76_flags]:no-message" ;; esac
      done
      chmod 755 "$t76_par"
      printf '%s\n' "$t76_calls" | grep -vE ' list --json$' | grep -q . && case_err="$case_err ancestor-$t76_lay:changed-cli-state"
      [ "$(t76_tree "$t76_pp")" = "$t76_before" ] || case_err="$case_err ancestor-$t76_lay:changed-files"
      t76_state="$t76_root/$engine/state-ancestor-late"; rm -rf "$t76_state"
      t76_stub_hide="$t76_par"
      t76_run "$engine" both "$t76_pp"
      t76_stub_hide=''
      chmod 755 "$t76_par"
      [ "$t76_rc" = 1 ] || case_err="$case_err ancestor-$t76_lay-late:rc=$t76_rc"
      case "$t76_err" in *'feature-crew: not removed: <P>'*'run again'*) ;; *) case_err="$case_err ancestor-$t76_lay-late:not-listed" ;; esac
      case "$t76_out" in *'Done.'*) case_err="$case_err ancestor-$t76_lay-late:printed-done" ;; esac
      t76_run "$engine" both "$t76_pp"
      if [ "$t76_lay" = link ]; then
        # A linked prefix is never cleaned through: the rerun only reports it.
        [ "$t76_rc" = 0 ] && [ "$(t76_tree "$t76_pp")" = "$t76_before" ] || case_err="$case_err ancestor-link-late:rerun(rc=$t76_rc)"
        case "$t76_out" in *'kept (linked folder): '*) ;; *) case_err="$case_err ancestor-link-late:not-reported" ;; esac
      else
        [ "$t76_rc" = 0 ] && [ "$(cd "$t76_pp" && find . \( -type f -o -type l \) | LC_ALL=C sort)" = "$t76_left" ] || case_err="$case_err ancestor-$t76_lay-late:rerun-did-not-finish(rc=$t76_rc)"
      fi
      rm -rf "$t76_par" "$t76_root/$engine/alias" "$t76_root/$engine/linkp"
    done
    # Any OS failure other than "missing" makes a folder unreachable, not absent:
    # a linked agents folder behind one that cannot be entered, or a link loop.
    t76_par="$t76_root/$engine/par"; rm -rf "$t76_par"; mkdir -p "$t76_par/private/agents"
    printf 'mine\n' > "$t76_par/private/agents/fc-pm.md"
    t76_state="$t76_root/$engine/state-linked-agents"; rm -rf "$t76_state"
    t76_seed "$p"; rm -rf "$p/agents"; ln -s "$t76_par/private/agents" "$p/agents"
    t76_before=$(t76_tree "$p")
    chmod 000 "$t76_par"
    for t76_flags in '' --check --dry-run; do
      t76_run "$engine" both "$p" $t76_flags
      [ "$t76_rc" = 2 ] || case_err="$case_err linked-agents[$t76_flags]:rc=$t76_rc"
      case "$t76_err" in *'feature-crew: cannot read <P>/agents'*) ;; *) case_err="$case_err linked-agents[$t76_flags]:no-message" ;; esac
    done
    chmod 755 "$t76_par"
    printf '%s\n' "$t76_calls" | grep -vE ' list --json$' | grep -q . && case_err="$case_err linked-agents:changed-cli-state"
    [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err linked-agents:changed-files"
    t76_state="$t76_root/$engine/state-linked-agents-late"; rm -rf "$t76_state"
    t76_stub_hide="$t76_par"
    t76_run "$engine" both "$p"
    t76_stub_hide=''
    chmod 755 "$t76_par"
    [ "$t76_rc" = 1 ] || case_err="$case_err linked-agents-late:rc=$t76_rc"
    case "$t76_err" in *'feature-crew: not removed: <P>/agents'*'run again'*) ;; *) case_err="$case_err linked-agents-late:not-listed" ;; esac
    case "$t76_out" in *'Done.'*) case_err="$case_err linked-agents-late:printed-done" ;; esac
    [ -f "$t76_par/private/agents/fc-pm.md" ] || case_err="$case_err linked-agents-late:removed-outside-file"
    rm -rf "$t76_par" "$p"
    t76_state="$t76_root/$engine/state-loop"; rm -rf "$t76_state"
    ln -s "$p" "$p"
    for t76_flags in '' --check --dry-run; do
      t76_run "$engine" both "$p" $t76_flags
      [ "$t76_rc" = 2 ] || case_err="$case_err link-loop[$t76_flags]:rc=$t76_rc"
      case "$t76_err" in *'feature-crew: cannot read <P>'*) ;; *) case_err="$case_err link-loop[$t76_flags]:no-message" ;; esac
    done
    printf '%s\n' "$t76_calls" | grep -vE ' list --json$' | grep -q . && case_err="$case_err link-loop:changed-cli-state"
    rm -f "$p"

    # An old fc-* file that becomes unreadable during the run is listed, not deleted.
    t76_state="$t76_root/$engine/state-fc-unreadable-late"; rm -rf "$t76_state"
    t76_seed "$p"
    t76_stub_hide="$p/agents/fc-pm.md"
    t76_run "$engine" both "$p"
    t76_stub_hide=''
    [ -f "$p/agents/fc-pm.md" ] && chmod 644 "$p/agents/fc-pm.md"
    [ "$t76_rc" = 1 ] || case_err="$case_err fc-unreadable-late:rc=$t76_rc"
    case "$t76_err" in *'feature-crew: not removed: <P>/agents/fc-pm.md'*'run again'*) ;; *) case_err="$case_err fc-unreadable-late:not-listed" ;; esac
    case "$t76_out" in *'Done.'*) case_err="$case_err fc-unreadable-late:printed-done" ;; esac
    [ -f "$p/agents/fc-pm.md" ] || case_err="$case_err fc-unreadable-late:deleted"
    t76_run "$engine" both "$p"
    [ "$t76_rc" = 0 ] && [ "$(cd "$p" && find . \( -type f -o -type l \) | LC_ALL=C sort)" = "$t76_left" ] || case_err="$case_err fc-unreadable-late:rerun-did-not-finish(rc=$t76_rc)"
  fi

  # An install that reports success but leaves the plugin unlisted removes nothing.
  t76_state="$t76_root/$engine/state-ghost"; rm -rf "$t76_state"
  t76_seed "$p"; t76_before=$(t76_tree "$p")
  t76_ghost=copilot
  t76_run "$engine" both "$p"
  t76_ghost=''
  [ "$t76_rc" = 1 ] || case_err="$case_err ghost:rc=$t76_rc"
  [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err ghost:removed-old-files"

  # Help wins over any other token, in both engines alike.
  t76_run "$engine" both "$p" --help --bogus
  [ "$t76_rc" = 0 ] || case_err="$case_err help:rc=$t76_rc"
  case "$t76_out" in *'removed even when edited'*) ;; *) case_err="$case_err help:no-edited-warning" ;; esac
  printf '%s' "$t76_out" > "$t76_root/help-$engine"

  # Only the CLIs on PATH are used; neither on PATH changes nothing.
  t76_state="$t76_root/$engine/state-claude"; rm -rf "$t76_state" "$p"
  t76_run "$engine" claude "$p" --source /src/feature-crew
  t76_expect claude-only 0 "$(printf 'feature-crew: plugin source /src/feature-crew; old install at <P>\n'
    printf 'run: claude plugin marketplace add /src/feature-crew --scope user\nstub: marketplace added\nrun: claude plugin install feature-crew@feature-crew --scope user\nstub: plugin installed\n'; printf '%s' "$t76_banner")"
  t76_state="$t76_root/$engine/state-none"; rm -rf "$t76_state"
  t76_seed "$p"; t76_before=$(t76_tree "$p")
  t76_run "$engine" none "$p"
  [ "$t76_rc" = 2 ] || case_err="$case_err no-cli:rc=$t76_rc"
  case "$t76_err" in *'feature-crew: neither claude nor copilot is on PATH'*) ;; *) case_err="$case_err no-cli:no-message" ;; esac
  [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err no-cli:touched-old-install"

  # Usage errors exit 2 before touching anything.
  for t76_bad in '--bogus' '--check --dry-run' '--check --uninstall' '--source' '--force'; do
    t76_run "$engine" both "$p" $t76_bad
    [ "$t76_rc" = 2 ] || case_err="$case_err usage[$t76_bad]:rc=$t76_rc"
  done
  [ "$(t76_tree "$p")" = "$t76_before" ] || case_err="$case_err usage:touched-old-install"
  installer_result "T76 $engine installs the plugin per CLI, then removes the old install; dry-run, check, failure, uninstall, usage"
done
[ "${#INSTALLERS[@]}" -eq 2 ] || skip "T76 ps1 installer (pwsh unavailable; set PWSH)"
if [ -f "$t76_root/help-sh" ] && [ -f "$t76_root/help-ps1" ]; then
  cmp -s "$t76_root/help-sh" "$t76_root/help-ps1" && ok "T76 both engines print the same help" \
    || bad "T76 help parity" "install.sh and install.ps1 print different help"
fi

# ---------------------------------------------------------------- T77
# The installers' fixed old-install lists must equal what tagged installers
# actually wrote (v3.1 through v5.3.1; v3.0's installer does not run), and
# every pre-fc file must have a published hash. Both engines carry the same lists.
case_err=""
t77_list() { # file, variable name: the quoted words of its one-line array
  grep -E "^\\\$?$2 *= *(@)?\(" "$1" | head -1 | grep -oE "[\"'][a-z-]+[\"']" | tr -d "\"'" | tr '\n' ' '
}
for t77_v in LEGACY_FC_AGENTS LEGACY_FC_SKILLS LEGACY_OLD_AGENTS LEGACY_OLD_SKILLS; do
  [ -n "$(t77_list install.sh "$t77_v")" ] || case_err="$case_err sh-missing:$t77_v"
  [ "$(t77_list install.sh "$t77_v")" = "$(t77_list install.ps1 "$t77_v")" ] || case_err="$case_err engines-differ:$t77_v"
done
{
  for n in $(t77_list install.sh LEGACY_FC_AGENTS); do echo "agents/$n.md"; done
  for n in $(t77_list install.sh LEGACY_FC_SKILLS); do echo "skills/$n"; done
  echo feature-crew.sha256
  for n in $(t77_list install.sh LEGACY_OLD_AGENTS); do echo "agents/feature-crew/$n.md"; done
  for n in $(t77_list install.sh LEGACY_OLD_SKILLS); do echo "skills/$n"; done
} | LC_ALL=C sort -u > "$installer_root/t77.want"
: > "$installer_root/t77.files"
for t77_tag in v3.1 v4.0 v5.0.0 v5.0.1 v5.1.0 v5.1.1 v5.2.0 v5.2.1 v5.3.0 v5.3.1; do
  t77_src="$installer_root/t77/$t77_tag"; t77_p="$installer_root/t77/$t77_tag-p"
  mkdir -p "$t77_src" && git -c core.autocrlf=false archive "$t77_tag" | tar -x -C "$t77_src" \
    || { case_err="$case_err $t77_tag:archive"; continue; }
  HOME="$installer_root/home" "$installer_bash" "$t77_src/install.sh" --prefix "$t77_p" --force > /dev/null 2>&1 \
    || { case_err="$case_err $t77_tag:install"; continue; }
  (cd "$t77_p" && find . -type f | sed 's#^\./##') >> "$installer_root/t77.files"
done
sed -E 's#^(skills/[^/]+)/.*#\1#' "$installer_root/t77.files" | LC_ALL=C sort -u > "$installer_root/t77.got"
cmp -s "$installer_root/t77.want" "$installer_root/t77.got" \
  || case_err="$case_err lists-differ:$(diff "$installer_root/t77.want" "$installer_root/t77.got" | grep '^[<>]' | tr '\n' ' ')"
for t77_rel in $(LC_ALL=C sort -u "$installer_root/t77.files" | grep -vE '^(agents/fc-|skills/fc-|feature-crew\.sha256$)'); do
  grep -qE "  $t77_rel\$" published.sha256 || case_err="$case_err unpublished:$t77_rel"
done
installer_result "T77 old-install lists equal what v3.1-v5.3.1 installed, in both engines; pre-fc files all have published hashes"

# ---------------------------------------------------------------- T78
# fc-clean removes a finished goal's leftovers: never while the goal is
# unfinished, only what a receipt proves this task created, and it asks once
# about the rest. Each clause is a literal sentence scoped to its own section;
# the flows that finish with it must name it; the wiki Usage direct-command
# list and both installer banners must name /fc-clean; and the skill stays
# within its approved 31 lines, counted byte-exactly as in T66. As in T62, each
# mutation must produce exactly its own diagnostic. The behavior checks then
# run the skill's own prune, compare-and-delete, and ignored-file commands in a
# fixture repository; each must catch the weaker command it replaces.
t78_labels=(
  no-backups
  goal-never-unfinished goal-active-unmet goal-ended-unachieved goal-archive-first goal-autopilot-before-complete
  receipt-identities receipt-recorded-returned receipt-names-not-proof
  remove-check-state remove-only-receipted remove-worktree remove-branch remove-stale-refs
  remove-stash remove-temp remove-process remove-checkpoint-last
  keep-uncertain keep-ask-once keep-report
  wire-bof-finish wire-classifier-receipts wire-discipline-receipt wire-debug-receipts
  usage-direct-command banner-sh banner-ps1 line-budget
)
t78_sections=(intro goal goal goal goal goal receipts receipts receipts
  remove remove remove remove remove remove remove remove remove keep keep keep
  bof classifier discipline debug commands sh ps1 budget)
t78_rules=(
  'with no backups'
  'Never clean while the goal is unfinished.'
  'An active `/goal` or Copilot autopilot objective not yet shown met is unfinished'
  'so is a goal that ended without being achieved, so ask instead.'
  'Archive first: the outcome is committed, pushed, and merged as authorized, and reported to the user with its evidence.'
  'In Copilot autopilot, clean before `task_complete`.'
  'A receipt names what a task created: the absolute path and inode of a `mktemp -d` root, a worktree path, a branch and its OID, a stash OID, a harness task id, or a PID with its start time and command.'
  'Flows record receipts in the checkpoint or their returned result; nested skills return them and never clean.'
  'Names alone never prove ownership.'
  'Check status, worktrees, sessions, and locks.'
  'Remove automatically only what a receipt covers, plus stale references, and re-check each receipt right before removing its item.'
  "**Worktree:** \`git worktree remove\`, never \`--force\`, only when it is unlocked, no session's working directory, its HEAD is in the base or among its merged PR's commits, and \`git status --porcelain --ignored --untracked-files=all\` lists nothing beyond its receipts."
  "**Branch:** only when no worktree has it checked out and its head is in the base or among its merged PR's commits, via \`git update-ref -d refs/heads/<branch> <oid>\` so a moved branch is kept."
  "**Stale references:** \`git worktree prune\` and \`git fetch --prune --no-prune-tags <remote> '+refs/heads/*:refs/remotes/<remote>/*'\`, which keep locked worktrees and local tags."
  '**Stash:** only by its recorded OID, once its content has landed.'
  '**Temp root:** only at its recorded path and inode; never empty, `/`, home, or a repository root, never through a link, never by glob.'
  "**Process:** through the harness's task controls, or by a PID whose start time and command still match its receipt."
  '**Checkpoint:** `$(git rev-parse --git-path fc-checkpoint.md)`, last.'
  'Keep dirty or unmerged work, stashes without a receipt, and anything uncertain'
  'list in one question everything kept that may be removable.'
  'Return to the updated base and report the final status and anything kept.'
  'Once the goal is achieved, finish with `/fc-clean`.'
  'returns its result, with receipts for anything it created, to the originating flow'
  'Record a receipt, as `/fc-clean` defines it, for each leftover you create, with temp files under one `mktemp -d` root.'
  'Return receipts for any scratch you created.'
  '`/fc-clean`'
  '/fc-clean'
  '/fc-clean'
  31
)
t78_contract() { # fc-clean (byte-exact), build-or-fix, run-discipline, fc-debug, wiki Usage, install.sh, install.ps1
  local intro goal receipts remove keep bof classifier discipline debug commands sh ps1 lines section i errors=""
  intro=$(printf '%s\n' "$1" | sed -n '/^# fc-clean$/,/^## /p')
  goal=$(printf '%s\n' "$1" | sed -n '/^## Goal gate$/,/^## /p')
  receipts=$(printf '%s\n' "$1" | sed -n '/^## Receipts$/,/^## /p')
  remove=$(printf '%s\n' "$1" | sed -n '/^## Remove$/,/^## /p')
  keep=$(printf '%s\n' "$1" | sed -n '/^## Keep, ask once, report$/,/^## /p')
  lines=$(printf '%s' "$1" | wc -l | tr -d ' ')
  bof=$(printf '%s\n' "$2" | sed -n '/^# fc-build-or-fix$/,/^## /p')
  classifier=$(printf '%s\n' "$2" | sed -n '/^## Need classifier/,/^## /p')
  discipline=$(printf '%s\n' "$3" | sed -n '/^## Checkpoint/,/^## /p')
  debug=$(printf '%s\n' "$4" | sed -n '/^## Report$/,/^## /p')
  commands=$(printf '%s\n' "$5" | sed -n '/^## Describe the need/,/^## /p')
  sh=$(printf '%s\n' "$6" | sed -n '/Available: \/fc-/,/delegate to an fc-/p')
  ps1=$(printf '%s\n' "$7" | sed -n '/Available: \/fc-/,/delegate to an fc-/p')
  for ((i=0; i<${#t78_rules[@]}; i++)); do
    case "${t78_sections[$i]}" in
      intro) section="$intro" ;;
      goal) section="$goal" ;;
      receipts) section="$receipts" ;;
      remove) section="$remove" ;;
      keep) section="$keep" ;;
      bof) section="$bof" ;;
      classifier) section="$classifier" ;;
      discipline) section="$discipline" ;;
      debug) section="$debug" ;;
      commands) section="$commands" ;;
      sh) section="$sh" ;;
      ps1) section="$ps1" ;;
      budget)
        [ "$lines" -le "${t78_rules[$i]}" ] || errors="$errors ${t78_labels[$i]}"
        continue ;;
    esac
    printf '%s\n' "$section" | grep -qF -- "${t78_rules[$i]}" \
      || errors="$errors ${t78_labels[$i]}"
  done
  printf '%s\n' "$errors"
}
t66_load skills/fc-clean/SKILL.md
t78_clean_text=$t66_loaded
t78_bof_text=$(cat skills/fc-build-or-fix/SKILL.md 2>/dev/null)
t78_discipline_text=$(cat skills/fc-build-or-fix/reference/run-discipline.md 2>/dev/null)
t78_debug_text=$(cat skills/fc-debug/SKILL.md 2>/dev/null)
t78_usage_text=$(cat wiki/Usage.md 2>/dev/null)
t78_sh_text=$(cat install.sh 2>/dev/null)
t78_ps1_text=$(cat install.ps1 2>/dev/null)
t78_err=$(t78_contract "$t78_clean_text" "$t78_bof_text" "$t78_discipline_text" "$t78_debug_text" \
  "$t78_usage_text" "$t78_sh_text" "$t78_ps1_text")
if [ -z "$t78_err" ]; then
  t78_root=$(mktemp -d)
  CLEANUP_PATHS+=("$t78_root")
  for ((t78_i=0; t78_i<${#t78_rules[@]}; t78_i++)); do
    t78_rule="${t78_rules[$t78_i]}"
    t78_kind=removal
    t78_m1="$t78_clean_text"; t78_m2="$t78_bof_text"; t78_m3="$t78_discipline_text"; t78_m4="$t78_debug_text"
    t78_m5="$t78_usage_text"; t78_m6="$t78_sh_text"; t78_m7="$t78_ps1_text"
    case "${t78_sections[$t78_i]}" in
      bof|classifier) t78_m2="${t78_m2/"$t78_rule"/}" ;;
      discipline) t78_m3="${t78_m3/"$t78_rule"/}" ;;
      debug) t78_m4="${t78_m4/"$t78_rule"/}" ;;
      commands) t78_m5="${t78_m5/"$t78_rule"/}" ;;
      sh) t78_m6="${t78_m6/"$t78_rule"/}" ;;
      ps1) t78_m7="${t78_m7/"$t78_rule"/}" ;;
      budget)
        t78_kind="$((t78_rule + 1))-line copy"
        printf '%s' "$t78_clean_text" > "$t78_root/SKILL.md"
        t78_pad=$((t78_rule + 1 - $(wc -l < "$t78_root/SKILL.md")))
        for ((t78_j=0; t78_j<t78_pad; t78_j++)); do printf '\n' >> "$t78_root/SKILL.md"; done
        t66_load "$t78_root/SKILL.md"
        t78_m1=$t66_loaded
        ;;
      *) t78_m1="${t78_m1/"$t78_rule"/}" ;;
    esac
    t78_mut_out=$(t78_contract "$t78_m1" "$t78_m2" "$t78_m3" "$t78_m4" "$t78_m5" "$t78_m6" "$t78_m7")
    if [ "$t78_mut_out" = " ${t78_labels[$t78_i]}" ]; then
      ok "T78 ${t78_kind} mutation: ${t78_labels[$t78_i]} rejected by its own check"
    else
      bad "T78 ${t78_kind} mutation: ${t78_labels[$t78_i]}" \
        "got '${t78_mut_out:-<empty>}', want ' ${t78_labels[$t78_i]}'"
    fi
  done
fi
[ -z "$t78_err" ] && ok "T78 static contract alarm: fc-clean cleans only a finished goal's receipted leftovers and asks once; flows finish with it; Usage, banners, and 31-line budget pinned" \
                   || bad "T78 fc-clean cleanup contract" "missing:$t78_err"

# Behavior: the skill's own commands, run in fixture repositories isolated from
# the user's git configuration.
t78_env() {
  unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
}
t78_prune_check() { # prune command -> diagnostics; a local tag must survive, a stale ref must go
  local d err=""
  t78_env; d=$(mktemp -d "$t78_root/prune.XXXXXX")
  git init -q --bare "$d/o.git" && git init -q "$d/w" && cd "$d/w" || return
  git remote add origin "$d/o.git"
  git commit -q --allow-empty -m init && git push -q origin HEAD:refs/heads/main HEAD:refs/heads/gone 2>/dev/null
  # Delete on the remote side only: a push deletion would also drop the local
  # tracking ref and leave nothing stale to prune.
  git fetch -q origin && git --git-dir="$d/o.git" update-ref -d refs/heads/gone
  git config fetch.pruneTags true && git tag local-only
  git rev-parse -q --verify refs/remotes/origin/gone >/dev/null || { printf ' fixture-without-stale-ref\n'; return; }
  eval "${1//<remote>/origin}" >/dev/null 2>&1
  git rev-parse -q --verify refs/tags/local-only >/dev/null || err="$err tag-deleted"
  git rev-parse -q --verify refs/remotes/origin/gone >/dev/null && err="$err stale-ref-kept"
  printf '%s\n' "$err"
}
t78_cas_check() { # delete command -> diagnostics; a moved branch must survive, the receipted one must go
  local d old new cmd err=""
  t78_env; d=$(mktemp -d "$t78_root/cas.XXXXXX")
  git init -q "$d/w" && cd "$d/w" || return
  git commit -q --allow-empty -m init && git branch feat
  old=$(git rev-parse feat)
  new=$(git commit-tree -p "$old" -m moved "$(git rev-parse "$old^{tree}")") && git update-ref refs/heads/feat "$new"
  cmd=${1//<branch>/feat}
  eval "${cmd//<oid>/$old}" >/dev/null 2>&1
  git rev-parse -q --verify refs/heads/feat >/dev/null || err="$err moved-branch-deleted"
  eval "${cmd//<oid>/$new}" >/dev/null 2>&1
  git rev-parse -q --verify refs/heads/feat >/dev/null && err="$err receipted-branch-kept"
  printf '%s\n' "$err"
}
t78_ignored_check() { # status command -> diagnostics; it must list a worktree's ignored and untracked files
  local d out err=""
  t78_env; d=$(mktemp -d "$t78_root/ignored.XXXXXX")
  git init -q "$d/w" && cd "$d/w" || return
  printf 'ign.db\n' > .gitignore && git add .gitignore && git commit -q -m gi
  # Hides untracked (and so ignored) files from a bare `status --ignored`;
  # plain `git worktree remove` then deletes them without a word.
  git config status.showUntrackedFiles no
  git worktree add -q "$d/wt" -b wtb 2>/dev/null && printf 'data\n' > "$d/wt/ign.db" && printf 'mine\n' > "$d/wt/user.txt" && cd "$d/wt" || return
  out=$(eval "$1" 2>/dev/null)
  printf '%s\n' "$out" | grep -q 'ign.db' || err="$err ignored-file-hidden"
  printf '%s\n' "$out" | grep -q 'user.txt' || err="$err untracked-file-hidden"
  printf '%s\n' "$err"
}
t78_behavior() { # label, check function, skill command, weaker command, its expected diagnostic
  local got weak
  if [ -z "$3" ]; then bad "T78 behavior: $1" "command missing from fc-clean"; return; fi
  got=$("$2" "$3"); weak=$("$2" "$4")
  [ -z "$got" ] && ok "T78 behavior: $1 holds with the skill's command" \
                || bad "T78 behavior: $1" "skill command failed:$got"
  [ "$weak" = " $5" ] && ok "T78 behavior mutation: \`$4\` caught as$weak" \
                      || bad "T78 behavior mutation: $1" "got '${weak:-<empty>}', want ' $5'"
}
t78_root=${t78_root:-$(mktemp -d)}; CLEANUP_PATHS+=("$t78_root")
t78_prune_cmd=$(printf '%s\n' "$t78_clean_text" | grep -o '`git fetch --prune[^`]*`' | head -1 | tr -d '`')
t78_cas_cmd=$(printf '%s\n' "$t78_clean_text" | grep -o '`git update-ref -d [^`]*`' | head -1 | tr -d '`')
t78_ignored_cmd=$(printf '%s\n' "$t78_clean_text" | grep -o '`git status --porcelain --ignored[^`]*`' | head -1 | tr -d '`')
t78_behavior "stale-ref prune keeps local tags" t78_prune_check "$t78_prune_cmd" 'git fetch --prune <remote>' tag-deleted
t78_behavior "stale-ref prune removes stale refs" t78_prune_check "$t78_prune_cmd" \
  "git fetch --no-prune-tags <remote> '+refs/heads/*:refs/remotes/<remote>/*'" stale-ref-kept
t78_behavior "branch delete keeps a moved branch" t78_cas_check "$t78_cas_cmd" 'git branch -D <branch>' moved-branch-deleted
t78_behavior "worktree check sees ignored and untracked files" t78_ignored_check "$t78_ignored_cmd" \
  'git status --porcelain --ignored' 'ignored-file-hidden untracked-file-hidden'

# ---------------------------------------------------------------- T67
# T67: the wiki publisher mirrors wiki/ exactly, and its test catches drift.
# scripts/test-wiki-publish.sh (also a named CI step) holds the checks. Each
# replay removes one rule from a scratch copy; the copy's test must fail with
# that rule's diagnostic, and the unmutated control must pass.
if [ ! -f scripts/test-wiki-publish.sh ]; then
  bad "T67 wiki publisher test exists" "scripts/test-wiki-publish.sh is missing"
elif ! t67_out=$(bash scripts/test-wiki-publish.sh 2>&1 < /dev/null); then
  bad "T67 wiki publisher test passes on the real tree" "$t67_out"
else
  t67_dir=$(mktemp -d)
  # Replace the first literal occurrence, and fail when it is absent, so a
  # replay can never pass by changing nothing.
  t67_sub() {
    python3 - "$@" <<'PY'
import sys
path, old, new = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
if old not in text:
    sys.exit("t67: pattern not found in " + path)
open(path, "w", encoding="utf-8").write(text.replace(old, new, 1))
PY
  }
  t67_missed=""
  t67_count=0
  while IFS='|' read -r t67_name t67_expect t67_cmd; do
    [ -n "$t67_name" ] || continue
    rm -rf -- "$t67_dir/copy"
    mkdir -p "$t67_dir/copy/.github/workflows"
    mkdir -p "$t67_dir/copy/.claude"
    cp -R scripts wiki "$t67_dir/copy/"
    cp .claude/CLAUDE.md "$t67_dir/copy/.claude/"
    cp .github/workflows/publish-wiki.yml "$t67_dir/copy/.github/workflows/"
    if ! ( cd "$t67_dir/copy" && eval "$t67_cmd" ) < /dev/null > /dev/null 2>&1; then
      t67_missed="$t67_missed $t67_name(apply)"
      continue
    fi
    t67_msg=$(bash "$t67_dir/copy/scripts/test-wiki-publish.sh" 2>&1 < /dev/null) && t67_rc=0 || t67_rc=$?
    if [ "$t67_name" = control ]; then
      [ "$t67_rc" -eq 0 ] || t67_missed="$t67_missed control"
    elif [ "$t67_rc" -eq 0 ] || ! printf '%s\n' "$t67_msg" | grep -Fq -- "$t67_expect"; then
      t67_missed="$t67_missed $t67_name"
    else
      t67_count=$((t67_count + 1))
    fi
  done <<'T67'
control||true
push-line|workflow is missing: HEAD:master|t67_sub .github/workflows/publish-wiki.yml 'push origin HEAD:master' 'push origin'
fresh-main|workflow is missing: ref: main|t67_sub .github/workflows/publish-wiki.yml 'ref: main' 'ref: ${{ github.sha }}'
paths-filter|filters main pushes|t67_sub .github/workflows/publish-wiki.yml 'branches: [main]' $'branches: [main]\n    paths: ["wiki/**"]'
unpinned-action|not pinned to a full commit SHA|t67_sub .github/workflows/publish-wiki.yml '@3d3c42e5aac5ba805825da76410c181273ba90b1' '@v7'
permission-swap|default permissions must be contents: read|t67_sub .github/workflows/publish-wiki.yml 'contents: read' 'contents: SWAP' && t67_sub .github/workflows/publish-wiki.yml 'contents: write' 'contents: read' && t67_sub .github/workflows/publish-wiki.yml 'contents: SWAP' 'contents: write'
job-guard|publish job must run only on main|t67_sub .github/workflows/publish-wiki.yml "if: github.ref == 'refs/heads/main'" 'if: true'
serialized|serialized without cancellation|t67_sub .github/workflows/publish-wiki.yml 'cancel-in-progress: false' 'cancel-in-progress: true'
stale-deletion|retained a deleted page|t67_sub scripts/publish-wiki.sh ' -delete' ''
nested-deletion|touched a nested destination page|t67_sub scripts/publish-wiki.sh ' -maxdepth 1' ''
nested-copy|copied a nested source page|t67_sub scripts/publish-wiki.sh 'pages=("$source_dir"/*.md)' 'pages=("$source_dir"/*.md "$source_dir"/*/*.md)'
branch-guard|not on master|t67_sub scripts/publish-wiki.sh '== "master" ]] ||' '== "master" ]] || true ||'
canonical-rule|makes wiki/ canonical|t67_sub .claude/CLAUDE.md 'only source of truth' 'primary source'
verify-rule|post-merge publish check|t67_sub .claude/CLAUDE.md 'confirm the `Publish wiki` run' 'watch the wiki'
broken-link|target does not exist: Missing-Page|printf '\n[Gone](Missing-Page)\n' >> wiki/Home.md
md-link|must omit .md|printf '\n[Home](Home.md)\n' >> wiki/Home.md
home-coverage|missing link to Architecture|t67_sub wiki/Home.md '](Architecture)' '](Development-and-Release)'
doc-center-rule|documentation center|t67_sub .claude/CLAUDE.md 'documentation center' 'documentation home'
english-only-rule|English-only agent context|t67_sub .claude/CLAUDE.md 'Load only the English wiki pages for routine agent context' 'Load the wiki pages'
zh-naming-rule|name the separate Chinese files|t67_sub .claude/CLAUDE.md '<Page>-zh-CN.md' '<Page>-cn.md'
zh-mention|outside the naming rule|printf '\nSee Home-zh-CN.\n' >> .claude/CLAUDE.md
home-zh-coverage|missing link to Usage-zh-CN|t67_sub wiki/Home-zh-CN.md '](Usage-zh-CN)' '](Architecture-zh-CN)'
missing-counterpart|missing language counterpart: Usage-zh-CN|rm wiki/Usage-zh-CN.md
missing-switch|missing language-switch link to Usage-zh-CN|t67_sub wiki/Usage.md '[简体中文](Usage-zh-CN)' ''
cross-language|must stay in the same language|printf '\n[Other](Architecture-zh-CN)\n' >> wiki/Usage.md
heading-parity|heading-depth sequences differ|printf '\n## Extra\n' >> wiki/Usage.md
legacy-marker|legacy language marker|printf '\n## English\n' >> wiki/Usage.md
title|does not start with a title|t67_sub wiki/Usage.md '# Usage' 'Usage'
nested-page|nested Markdown pages are not allowed|mkdir wiki/sub && printf '# Nested\n' > wiki/sub/Deep.md
ascii-name|flat ASCII name|printf '# Page\n' > wiki/Über.md
english-cjk|Chinese text in an English page|printf '\n中文\n' >> wiki/Usage.md
chinese-without-cjk|no Chinese text in a Chinese page|printf '# Usage\n\n[English](Usage)\n' > wiki/Usage-zh-CN.md
ref-missing|target does not exist: Missing-Ref|printf '\n[gone]: Missing-Ref\n' >> wiki/Home.md
ref-md|must omit .md: Usage.md|printf '\n[md]: Usage.md\n' >> wiki/Home.md
ref-cross-language|must stay in the same language: Development-and-Release-zh-CN|printf '\n[zh]: Development-and-Release-zh-CN\n' >> wiki/Usage.md
ref-switch|missing language-switch link to Usage-zh-CN|t67_sub wiki/Usage.md '[简体中文](Usage-zh-CN)' '[zh]: Usage-zh-CN'
ref-home|missing link to Architecture|t67_sub wiki/Home.md '[Architecture](Architecture)' 'Architecture' && printf '\n[arch]: Architecture\n' >> wiki/Home.md
code-switch|missing language-switch link to Usage-zh-CN|t67_sub wiki/Usage.md '[简体中文](Usage-zh-CN)' '`[简体中文](Usage-zh-CN)`'
code-home|missing link to Architecture|t67_sub wiki/Home.md '[Architecture](Architecture)' '`[Architecture](Architecture)`'
indented-switch|missing language-switch link to Usage-zh-CN|t67_sub wiki/Usage.md '[简体中文](Usage-zh-CN)' '    [简体中文](Usage-zh-CN)'
raw-html|raw HTML is not allowed|t67_sub wiki/Home.md '- [Architecture](Architecture)' $'<!--\n- [Architecture](Architecture)\n-->'
html-link|raw HTML is not allowed|printf '\nSee <a href="Missing">this</a>.\n' >> wiki/Home.md
switch-label|missing language-switch link to Usage-zh-CN|t67_sub wiki/Usage.md '[简体中文](Usage-zh-CN)' '[Chinese](Usage-zh-CN)'
home-pipe|missing link to Architecture|t67_sub wiki/Home.md '[Architecture](Architecture)' '[Archi|tecture](Architecture)'
home-escape|missing link to Architecture|t67_sub wiki/Home.md '[Architecture](Architecture)' '[Architecture\](Architecture)'
home-backtick|missing link to Architecture|t67_sub wiki/Home.md '[Architecture](Architecture)' '[Arch`itecture](Architecture) x`'
fence-info|missing link to Usage|t67_sub wiki/Home.md '- [Usage](Usage)' $'```\n```text\n- [Usage](Usage)\n```'
fence-backtick-info|raw HTML is not allowed|printf '\n``` a`b\n<details>\n' >> wiki/Home.md
fence-indent|code fences must start at column 0|printf '\n\t```\n' >> wiki/Home.md
html-details|raw HTML is not allowed|printf '\nSee <details>\n' >> wiki/Home.md
multiline-link|target does not exist: Missing-Multi|printf '\n[broken\nlink](Missing-Multi)\n' >> wiki/Home.md
nested-link|target does not exist: Missing-Nested|printf '\n[a [b] c](Missing-Nested)\n' >> wiki/Home.md
quote-def|target does not exist: Missing-Quote|printf '\n> [q]: Missing-Quote\n' >> wiki/Home.md
nextline-def|target does not exist: Missing-Next|printf '\n[n]:\n  Missing-Next\n' >> wiki/Home.md
multiline-def|target does not exist: Missing-Label|printf '\n[multi\nlabel]: Missing-Label\n' >> wiki/Home.md
sidebar-required|shared sidebar is missing|rm wiki/_Sidebar.md
sidebar-chinese-default|Chinese section must start collapsed|t67_sub wiki/_Sidebar.md '<details lang="zh-CN">' '<details lang="zh-CN" open>'
sidebar-missing-group|sidebar task headings|sed -i.bak '/^### Contribute$/d' wiki/_Sidebar.md
sidebar-renamed-group|sidebar task headings|t67_sub wiki/_Sidebar.md '### 工作原理' '### 入门'
sidebar-default|English section must start expanded|t67_sub wiki/_Sidebar.md ' open>' '>'
sidebar-close|unclosed sidebar section|python3 -c 'from pathlib import Path;p=Path("wiki/_Sidebar.md");p.write_text(p.read_text().rstrip().removesuffix("</details>"))'
sidebar-empty-label|unsupported sidebar markup|sed -i.bak '/](Home)$/s/\[.*\]/[]/' wiki/_Sidebar.md
sidebar-unpaired-special|page files need a flat ASCII name|cp wiki/_Sidebar.md wiki/_Sidebar-zh-CN.md
sidebar-target|sidebar target does not exist|t67_sub wiki/_Sidebar.md '](Usage-zh-CN)' '](Missing-Guide)'
sidebar-language|wrong language in sidebar section|t67_sub wiki/_Sidebar.md '](Usage-zh-CN)' '](Usage)'
sidebar-duplicate|duplicate sidebar link|t67_sub wiki/_Sidebar.md '](Usage)' '](Home)'
sidebar-summary-boundary|blank line after sidebar summary|sed -i.bak '/<summary>.*English.*<\/summary>/{n;d;}' wiki/_Sidebar.md
sidebar-link-html|unsupported sidebar markup|t67_sub wiki/_Sidebar.md '[Overview](Home)' '[<b>Overview</b>](Home)'
sidebar-task-heading|unsupported sidebar markup|t67_sub wiki/_Sidebar.md '### Start here' '**Start here**'
sidebar-order|sidebar groups or link order differ|t67_sub wiki/_Sidebar.md '](Home-zh-CN)' '](SWAP)' && t67_sub wiki/_Sidebar.md '](Usage-zh-CN)' '](Home-zh-CN)' && t67_sub wiki/_Sidebar.md '](SWAP)' '](Usage-zh-CN)'
sidebar-coverage|missing sidebar link to Architecture-zh-CN|sed -i.bak '/](Architecture-zh-CN)/d' wiki/_Sidebar.md
sidebar-html|unsupported sidebar markup|printf '\n<script>bad</script>\n' >> wiki/_Sidebar.md
T67
  rm -rf -- "$t67_dir"
  if [ -z "$t67_missed" ]; then
    ok "T67 wiki publisher mirrors wiki/ exactly; ${t67_count} removal replays each fail with their diagnostic"
  else
    bad "T67 wiki publisher replays" "not caught:$t67_missed"
  fi
fi

# ---------------------------------------------------------------- T71
# A skill's frontmatter `model` switches the main session for the rest of the
# turn, which hardcodes the main agent's model (issue #54). Only the leading
# --- block counts; body prose may say "model:".
# Each engine exits 0 when the leading frontmatter sets a `model` key.
t71_has_model_yaml() {
  python3 - "$1" <<'T71PY'
import sys, yaml
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
if not lines or lines[0].rstrip("\r") != "---":
    sys.exit(1)
ends = [i for i in range(1, len(lines)) if lines[i].rstrip("\r") == "---"]
if not ends:
    sys.exit(1)
try:
    data = yaml.safe_load("\n".join(lines[1:ends[0]])) or {}
except yaml.YAMLError:
    sys.exit(0)  # unparsable frontmatter fails closed, as pinned
sys.exit(0 if isinstance(data, dict) and "model" in data else 1)
T71PY
}
t71_has_model_awk() { # fallback: ignore spaces and quotes around the key
  awk -v q="'" 'NR == 1 { sub(/\r$/, ""); if ($0 != "---") exit 1; next }
       { sub(/\r$/, "") } $0 == "---" { exit 1 }
       { key = $0; gsub(/[ \t"]/, "", key); gsub(q, "", key) }
       key ~ /^model:/ { found = 1; exit }
       END { exit !found }' "$1"
}
t71_engines=(awk)
if python3 -c 'import yaml' >/dev/null 2>&1; then
  t71_engines=(yaml awk)
else
  skip "T71 no YAML parser — skill pins checked by the awk fallback only"
fi
t71_has_model() { "t71_has_model_${t71_engines[0]}" "$1"; }
t71_pinned=""
for f in $(skill_files); do t71_has_model "$f" && t71_pinned="$t71_pinned $f"; done
[ -z "$t71_pinned" ] && ok "T71 no skill frontmatter pins the main agent's model" \
                     || bad "T71 skill model pin" "pinned:$t71_pinned"
# Every spelling that parses to a `model` key must be caught; body prose must not.
t71_dir="$(mktemp -d)"
CLEANUP_PATHS+=("$t71_dir")
t71_cases=(
  'plain|pin|model: sonnet'
  'spaced|pin|model : sonnet'
  'double-quoted|pin|"model": sonnet'
  "single-quoted|pin|'model': sonnet"
  'body-prose|clean|'
)
for t71_engine in "${t71_engines[@]}"; do
  for t71_case in "${t71_cases[@]}"; do
    IFS='|' read -r t71_label t71_want t71_line <<<"$t71_case"
    t71_file="$t71_dir/$t71_label.md"
    if [ -n "$t71_line" ]; then
      printf -- '---\nname: x\n%s\ndescription: y\n---\nbody\n' "$t71_line" > "$t71_file"
    else
      printf -- '---\nname: x\ndescription: y\n---\nmodel: sonnet\n' > "$t71_file"
    fi
    if "t71_has_model_$t71_engine" "$t71_file"; then t71_got=pin; else t71_got=clean; fi
    [ "$t71_got" = "$t71_want" ] && ok "T71 replay ($t71_engine): $t71_label frontmatter reads as $t71_want" \
                                 || bad "T71 replay ($t71_engine): $t71_label" "got $t71_got, want $t71_want"
  done
done

# ---------------------------------------------------------------- T79
# The plugin's SessionStart hook puts the routing contract into every session
# on both hosts. Claude Code reads only hookSpecificOutput.additionalContext
# and Copilot CLI only the top-level additionalContext, so routing.json holds
# the same text under both; keeping it in a file keeps JSON off the command
# line, where Windows argv quoting into PowerShell strips double quotes. The
# check runs the configured commands themselves, from a root with a space in
# its path, from a working directory outside it: `command` under bash, and
# `powershell` under pwsh when available (FC_STRICT fails a missing pwsh).
t79_check() { # $1 = plugin root, $2 = pwsh path or empty; prints issues
  python3 - "$1" "$2" <<'PY'
import json, os, pathlib, subprocess, sys
root, pwsh = pathlib.Path(sys.argv[1]), sys.argv[2]
errs = []
def load(p):
    try:
        return json.loads((root / p).read_text())
    except Exception:
        errs.append(f"{p}:unreadable"); return {}
hooks, routing = load("hooks/hooks.json"), load("hooks/routing.json")
events = hooks.get("hooks") or {}
if list(events) != ["SessionStart"]: errs.append("events-not-only-SessionStart")
groups = events.get("SessionStart") or [{}]
if len(groups) != 1 or "matcher" in groups[0]: errs.append("one-group-without-matcher")
entries = groups[0].get("hooks") or [{}]
entry = entries[0]
if len(entries) != 1 or entry.get("type") != "command": errs.append("one-command-hook")
hso = routing.get("hookSpecificOutput") or {}
text = hso.get("additionalContext", "")
if set(routing) != {"additionalContext", "hookSpecificOutput"}: errs.append("routing-keys")
if hso != {"hookEventName": "SessionStart", "additionalContext": text}: errs.append("hook-specific-output-shape")
if routing.get("additionalContext") != text: errs.append("host-texts-differ")
if not text.isascii() or not 0 < len(text) <= 1300: errs.append("text-not-ascii-or-over-1300")
# The contract's clauses: what triggers routing, the think-first pass, re-routing
# grown scope, delivery and review, routing plain questions, autonomy, and the
# answer style: answer first, the user's language, facts kept, full prose for
# safety, no reasoning cap, and the user's own style winning.
for need in ("build, fix, change, refactor, implement, add, or extend code", "invoke /fc-build-or-fix before editing",
             "researches, brainstorms, and asks the user before building",
             "grows mid-way", "route the new scope through /fc-build-or-fix", "/fc-ship", "/fc-review",
             "evidence from several places goes to /fc-research", "a choice between approaches to /fc-brainstorm",
             "an unexplained failure to /fc-debug", "answer simple questions directly",
             "In a /goal or Copilot autopilot session", "'you handle all', ask the user nothing",
             "Answer style: lead with the answer in plain words and the user's language.",
             "Use short sentences and common terms; cut preamble, signposting, recaps, and filler, but keep every fact, qualifier, and negation.",
             "Keep code, commands, and errors exact.",
             "Write in full for safety warnings, destructive-action confirmations, and on request.",
             "Trim padding, never reasoning.", "The user's own style or request wins."):
    if need not in text: errs.append(f"text-missing:{need}")
if "| One discoverable fact |" in text: errs.append("text-duplicates-classifier")
def run(argv, var):
    env = dict(os.environ); env.pop("CLAUDE_PLUGIN_ROOT", None); env.pop("COPILOT_PLUGIN_ROOT", None)
    env[var] = str(root)
    try:
        out = subprocess.run(argv, env=env, cwd="/", capture_output=True, text=True, timeout=60).stdout
        return json.loads(out) == routing
    except Exception:
        return False
if not run(["bash", "-c", entry.get("command", "")], "CLAUDE_PLUGIN_ROOT"): errs.append("bash-command-output")
if pwsh and not run([pwsh, "-NoProfile", "-Command", entry.get("powershell", "")], "COPILOT_PLUGIN_ROOT"):
    errs.append("powershell-command-output")
print(" ".join(errs))
PY
}
t79_mutate() { # $1 = plugin root, $2 = mutation
  python3 - "$1" "$2" <<'PY'
import json, pathlib, sys
root, m = pathlib.Path(sys.argv[1]), sys.argv[2]
hp, rp = root / "hooks/hooks.json", root / "hooks/routing.json"
h, r = json.loads(hp.read_text()), json.loads(rp.read_text())
e = h["hooks"]["SessionStart"][0]["hooks"][0]
if m == "texts-differ": r["additionalContext"] += " x"
elif m == "single-quoted-root": e["command"] = e["command"].replace('"', "'")
elif m == "unquoted-root": e["command"] = e["command"].replace('"', "")
elif m == "no-literal-path": e["powershell"] = e["powershell"].replace("-LiteralPath", "-Path")
elif m == "matcher": h["hooks"]["SessionStart"][0]["matcher"] = "startup"
elif m == "over-cap": r["additionalContext"] = r["hookSpecificOutput"]["additionalContext"] = r["additionalContext"] + "x" * 1300
elif m == "no-ship": r["additionalContext"] = r["hookSpecificOutput"]["additionalContext"] = r["additionalContext"].replace("/fc-ship", "shipping")
elif m == "event-name": r["hookSpecificOutput"]["hookEventName"] = "UserPromptSubmit"
elif m in ("no-trigger", "no-reroute", "no-think-first", "no-question-routing", "no-autonomy", "no-answer-first",
           "no-user-language", "no-preserve", "no-full-prose", "no-on-request", "no-plain-terms", "no-exact-code", "no-reasoning-guard", "no-user-wins"):
    cut = {"no-trigger": "When a request asks to build, fix, change, refactor, implement, add, or extend code, ",
           "no-reroute": "If a task grows mid-way into a new repository, refactor, or release, route the new scope through /fc-build-or-fix. ",
           "no-think-first": ", and other work researches, brainstorms, and asks the user before building",
           "no-question-routing": "A question that needs evidence from several places goes to /fc-research, a choice between approaches to /fc-brainstorm, and an unexplained failure to /fc-debug; answer simple questions directly. ",
           "no-autonomy": " In a /goal or Copilot autopilot session, or after the user says 'you handle all', ask the user nothing; /fc-build-or-fix says how to decide alone.",
           "no-answer-first": "lead with the answer in plain words",
           "no-user-language": " and the user's language",
           "no-preserve": ", but keep every fact, qualifier, and negation",
           "no-full-prose": "Write in full for ",
           "no-on-request": ", and on request",
           "no-plain-terms": "Use short sentences and common terms; ",
           "no-exact-code": " Keep code, commands, and errors exact.",
           "no-reasoning-guard": " Trim padding, never reasoning.",
           "no-user-wins": " The user's own style or request wins."}[m]
    assert cut in r["additionalContext"], m
    r["additionalContext"] = r["hookSpecificOutput"]["additionalContext"] = r["additionalContext"].replace(cut, "")
hp.write_text(json.dumps(h)); rp.write_text(json.dumps(r))
PY
}
if ! command -v python3 >/dev/null 2>&1; then
  skip "T79 session routing hook (python3 unavailable)"
else
  t79_dir=$(mktemp -d); CLEANUP_PATHS+=("$t79_dir")
  t79_root="$t79_dir/plugin [root]"
  mkdir -p "$t79_root"
  cp -R hooks "$t79_root/" 2>/dev/null
  t79_out=$(t79_check "$t79_root" "${PWSH_BIN:-}")
  [ -z "$t79_out" ] && ok "T79 SessionStart hook prints the routing contract for both hosts (bash${PWSH_BIN:+ and pwsh})" \
                    || bad "T79 session routing hook" "issues:${t79_out:-python-failed}"
  [ -n "${PWSH_BIN:-}" ] || skip "T79 PowerShell hook command (pwsh unavailable; set PWSH)"
  # A mutation counts only against a clean baseline; otherwise every mutation
  # "fails" for the baseline's reason and the check proves nothing.
  [ -z "$t79_out" ] && for t79_m in texts-differ single-quoted-root matcher over-cap no-ship event-name no-trigger no-reroute no-think-first no-question-routing no-autonomy no-answer-first no-user-language no-preserve no-full-prose no-on-request no-plain-terms no-exact-code no-reasoning-guard no-user-wins unquoted-root ${PWSH_BIN:+no-literal-path}; do
    rm -rf "$t79_root/hooks"; cp -R hooks "$t79_root/"
    t79_mutate "$t79_root" "$t79_m"
    [ -n "$(t79_check "$t79_root" "${PWSH_BIN:-}")" ] && ok "T79 mutation caught: $t79_m" \
                                                       || bad "T79 mutation survived" "$t79_m"
  done
fi


# ---------------------------------------------------------------- T80
# v6.3.0 think first: Standard and Complex run research, brainstorm, and grill
# before the spec; only an explicit skip removes that pass; an autonomous
# session (/goal, Copilot autopilot, "you handle all") asks the user nothing,
# waives only user-owned approvals, and takes the safe default on one-way
# doors. One canonical paragraph in fc-build-or-fix; every place that asks the
# user points to it. Section-scoped like T70: each clause counts only in its own
# section, replaced wording stays gone, and removing one clause must produce
# exactly its own diagnostic.
t80_err=""
t80_doc_bof=skills/fc-build-or-fix/SKILL.md
t80_doc_pm=agents/fc-pm.md
t80_doc_complex=skills/fc-build-or-fix/reference/complex-track.md
t80_doc_brainstorm=skills/fc-brainstorm/SKILL.md
t80_doc_grill=skills/fc-grill-me/SKILL.md
t80_doc_ship=skills/fc-ship/SKILL.md
t80_doc_clean=skills/fc-clean/SKILL.md
t80_doc_survey=skills/fc-build-or-fix/reference/industry-survey.md
t80_doc_design=skills/fc-build-or-fix/reference/design-check.md
t80_doc_readme=README.md
t80_docs=(bof pm complex brainstorm grill ship clean survey design readme)
# label|doc|section start|section end|clause
t80_rules=(
  'tf-sequence|bof|^## Step 1|^## |Standard and Complex run `/fc-research`, then `/fc-brainstorm`, then `/fc-grill-me` before the spec'
  'tf-return-to-pm|bof|^## Step 1|^## |each returning to the PM before the next starts'
  'tf-chosen-approach|bof|^## Step 1|^## |an approach the user already chose enters the panel as one stance.'
  'tf-one-round|bof|^## Step 1|^## |The grill always asks at least one round: the open decisions, or one question confirming the plan, never invented ones.'
  'tf-explicit-skip|bof|^## Step 1|^## |Only an explicit request such as "skip the research" or "no questions, just build it" skips all three, for that change only'
  'tf-skip-note|bof|^## Step 1|^## |say in one line what was skipped.'
  'tf-go-for-it|bof|^## Step 1|^## |A plain approval such as "go for it" skips nothing.'
  'tf-autonomy-modes|bof|^## Step 1|^## |Autonomy means a Claude Code `/goal` or Copilot autopilot session, or the user saying "you handle all"'
  "tf-autonomy-lifetime|bof|^## Step 1|^## |it lasts through that goal's cleanup and final report, then clears."
  'tf-auto-mode|bof|^## Step 1|^## |Auto mode alone is not autonomy.'
  'tf-checkpoint|bof|^## Step 1|^## |Record a skip or autonomy in the checkpoint.'
  'tf-ask-nothing|bof|^## Step 1|^## |Under autonomy, ask the user nothing: research and brainstorm still run, and an autopilot continuation does not cancel them'
  "tf-own-call|bof|^## Step 1|^## |answer every user question and waive every user-owned approval with your recommendation, record each as your call, never the user's"
  'tf-gate-boundary|bof|^## Step 1|^## |Autonomy never stands in for a cross-family review, Tech Lead approval, verification evidence, spec compliance, or host permissions, and never passes an unsatisfied gate.'
  'tf-one-way-door|bof|^## Step 1|^## |On a one-way door take the safe default: keep the stated requirement, stay under every line and dispatch cap, keep uncertain leftovers, and merge or release only when the goal or instruction covers delivery.'
  'classifier-pass-not-routing|bof|^## Need classifier|^## |The *Think first* pass below is not routing: it is a fixed top-level sequence whose skills each return to the PM before the next starts, with no nesting and no cycles.'
  'standard-think-first|bof|^### Standard|^### |take the approaches and recommendation from `/fc-brainstorm`, settle the direction and decisions with `/fc-grill-me`, then write a bullet spec in chat'
  'complex-entry|bof|^### Complex|^## |Entry requires an approved spec written after the *Think first* pass, or inline after an explicit skip'
  'gates-autonomy|bof|^## Hard gates|^## |Autonomy (*Think first*) waives only gates 1–3.'
  'pm-autonomy|pm|^## User override|^## |Under autonomy (*Think first* in `/fc-build-or-fix`) the agent waives these approvals itself and records each as its call.'
  'complex-spec-pass|complex|^## Flow|^## |Then take the approaches from `/fc-brainstorm`, settle decisions with `/fc-grill-me`, and write the spec'
  'complex-spec-skip|complex|^## Flow|^## |write it inline without them only after an explicit skip.'
  'complex-spec-waiver|complex|^## Flow|^## |Under autonomy, the recorded waiver (*Think first* in `/fc-build-or-fix`) is the evidence.'
  'complex-plan-waiver|complex|^## Flow|^## |7. **User approves the plan.** Hard gate. Under autonomy, the recorded waiver is the evidence.'
  "brainstorm-flow-no-grill|brainstorm|^## 1 — Frame|^## |If another flow invoked this skill, do not grill: list the missing requirement in your result for that flow's grill."
  'brainstorm-pipeline|brainstorm|^## 5 — Spec|^## |If another flow invoked this skill, return the approaches and your recommendation to it now, without writing or approving a spec'
  'brainstorm-confirm-round|brainstorm|^## 5 — Spec|^## |or for one question confirming the plan when none remain'
  'brainstorm-no-bof|brainstorm|^## 5 — Spec|^## |Never invoke `/fc-build-or-fix` from inside a flow.'
  'grill-autonomy|grill|^Four rules:|^## |In an autonomous session (*Think first* in `/fc-build-or-fix`), ask nothing: answer each question with your recommendation, record it as your call, and report it.'
  'ship-autonomy|ship|^## 1 — Authorize|^## |ask nothing: the goal or instruction is the approval, and merge or release only when it covers delivery.'
  'clean-autonomy|clean|^## Keep, ask once, report|^## |In an autonomous session (*Think first* in `/fc-build-or-fix`), keep them and report instead of asking.'
  'survey-when|survey|^## When|^## |Survey before every Standard and Complex design unless the user explicitly skipped research for that change'
  'survey-autonomy|survey|^## Requirement trade-offs|^## |In an autonomous session the compliant design stands and the row is reported.'
  'design-panel|design|^## Second opinion|^## |A Standard design whose `/fc-brainstorm` panel ran already has its second opinion, so this applies to Complex plans and to Standard work after an explicit skip.'
  'readme-think-first|readme|^## Features|^## |- **Think first:** Standard and Complex changes research, compare three approaches, and ask you before the spec'
)
# label|doc|replaced wording that must stay absent from the whole document
t80_stale=(
  'bof-old-complex-entry|bof|Entry requires an approved spec from `/fc-brainstorm` or one written inline'
  'complex-old-spec-source|complex|From `/fc-brainstorm`, or write one inline.'
  'brainstorm-old-handoff|brainstorm|return the approved spec and approval evidence to the originator'
  'brainstorm-old-frame-grill|brainstorm|If a user-owned requirement is missing, use the canonical need classifier'
  'brainstorm-old-grill-scope|brainstorm|invoke `/fc-grill-me` only for remaining user-owned decisions'
  'survey-old-exemption|survey|Survey before the first design unless the design is super straightforward'
  'readme-two-designs|readme|Two designs before building'
)
t80_contract() { # root holding the t80_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t80_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t80_doc_$doc"
    section=$(sed -n "/$from/,/$to/p" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  for entry in "${t80_stale[@]}"; do
    IFS='|' read -r label doc text <<< "$entry"
    path="t80_doc_$doc"
    grep -qF -- "$text" "$1/${!path}" 2>/dev/null && errors="$errors stale:$label"
  done
  printf '%s\n' "$errors"
}
t80_out=$(t80_contract .)
t80_err="$t80_err$t80_out"
if [ -z "$t80_err" ]; then
  t80_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t80_mut")
  for t80_doc in "${t80_docs[@]}"; do
    t80_path="t80_doc_$t80_doc"
    mkdir -p "$t80_mut/$(dirname "${!t80_path}")" && cp "${!t80_path}" "$t80_mut/${!t80_path}"
  done
  for t80_entry in "${t80_rules[@]}"; do
    IFS='|' read -r t80_label t80_doc t80_from t80_to t80_text <<< "$t80_entry"
    t80_path="t80_doc_$t80_doc"
    t80_orig=$(cat "${!t80_path}")
    printf '%s\n' "${t80_orig/"$t80_text"/}" > "$t80_mut/${!t80_path}"
    t80_mut_out=$(t80_contract "$t80_mut")
    cp "${!t80_path}" "$t80_mut/${!t80_path}"
    if [ "$t80_mut_out" = " $t80_label" ]; then
      ok "T80 removal mutation: $t80_label rejected by its own check"
    else
      bad "T80 removal mutation: $t80_label" "got '${t80_mut_out:-<empty>}', want ' $t80_label'"
    fi
  done
fi
[ -z "$t80_err" ] && ok "T80 static contract alarm: think-first pass, explicit skip, and autonomy pinned with their pointers" \
                   || bad "T80 think-first contract" "missing:$t80_err"

# ---------------------------------------------------------------- T81
# v6.4.0 designer role (#72): fc-designer writes the UI/UX brief before the
# plan and critiques the running UI after the build, only when a user-visible
# interface changes. The brief is authoring that the spec audit covers; the
# critique is a hard-gate review through the selector. The user's preference or
# the existing design system wins over every default. Section-scoped like T80:
# each clause counts only in its own section, which ends before the line that
# starts the next one, and removing one clause must produce exactly its own
# diagnostic. Relocating a dispatch to the next step is also rejected.
t81_err=""
t81_doc_designer=agents/fc-designer.md
t81_doc_bof=skills/fc-build-or-fix/SKILL.md
t81_doc_complex=skills/fc-build-or-fix/reference/complex-track.md
t81_doc_claude=.claude/CLAUDE.md
t81_docs=(designer bof complex claude)
# label|doc|section start|section end|clause
t81_rules=(
  'when-not|designer|^---$|^---$|Dispatched by /fc-build-or-fix only when a user-visible interface changes; not for code review.'
  'user-wins|designer|^# Designer$|^## |An explicit user preference or the project'"'"'s existing design system always wins over every default below.'
  'brief-extend|designer|^## Brief mode$|^## |Read the existing screens, tokens, and components first, and extend them.'
  'brief-acceptance|designer|^## Brief mode$|^## |each item worded as an acceptance check'
  'brief-full-coverage|designer|^## Brief mode$|^## |as short as full coverage allows'
  'brief-purpose|designer|^## Brief mode$|^## |the audience, the one main task, and what success looks like.'
  'brief-system|designer|^## Brief mode$|^## |4–6 hex color tokens with roles, font roles, and a spacing and type scale.'
  'brief-boldness|designer|^## Brief mode$|^## |Spend boldness in one place'
  'brief-states|designer|^## Brief mode$|^## |empty, loading, error, success, disabled, hover, and focus'
  'brief-options|designer|^## Brief mode$|^## |2–3 options at 1440, 768, and 375 px, then your recommendation'
  'brief-anti-defaults|designer|^## Brief mode$|^## |Inter everywhere, purple gradients, uniform rounded shadowed cards, uppercase eyebrows, arrows on every action, and repeated entrance animations.'
  'brief-non-web|designer|^## Brief mode$|^## |Non-web interfaces follow their platform'"'"'s own guidelines'
  'critique-running|designer|^## Critique mode$|^## |Judge the running interface, not the diff.'
  'critique-brief|designer|^## Critique mode$|^## |Check it against the brief first.'
  'critique-non-web|designer|^## Critique mode$|^## |A non-web interface is captured in its own runtime and checked against its platform'"'"'s guidelines instead of the web tools.'
  'critique-widths|designer|^## Critique mode$|^## |capture your own with Playwright through Bash, at 1440, 768, and 375 px'
  'critique-dark-mode|designer|^## Critique mode$|^## |in dark mode too when the product has one'
  'critique-axe|designer|^## Critique mode$|^## |Run axe with the WCAG 2.2 AA tags and require zero violations'
  'critique-keyboard|designer|^## Critique mode$|^## |walk every flow by keyboard, because automation finds only part of WCAG.'
  'critique-heuristics|designer|^## Critique mode$|^## |Nielsen'"'"'s 10 usability heuristics'
  'critique-thresholds|designer|^## Critique mode$|^## |text contrast 4.5:1, large text and controls 3:1, targets at least 24×24 px, focus visible and never fully hidden'
  'critique-guidelines|designer|^## Critique mode$|^## |(https://github.com/vercel-labs/web-interface-guidelines)'
  'critique-no-runtime|designer|^## Critique mode$|^## |With no runtime, report "cannot verify"; never pass on code alone.'
  'critique-verdict|designer|^## Critique mode$|^## |**Verdict:** PASS | CRITICAL | IMPORTANT'
  'critique-blockers|designer|^## Critique mode$|^## |List every CRITICAL and every unmet brief item, because each blocks the gate on its own; otherwise report the single most material finding.'
  'standard-brief|bof|^2\. Think first|^3\. |For a new screen, layout, or interaction (gate 2), dispatch `feature-crew:fc-designer` in brief mode with an explicit `model` override from the authoring rule and fold its brief into the spec.'
  'standard-critique|bof|^7\. |^8\. |For a new screen, layout, or interaction, first dispatch `feature-crew:fc-designer` in critique mode with the selector below'
  'complex-brief|complex|^2\. \*\*Spec|^3\. |For a new screen, layout, or interaction, fold a `feature-crew:fc-designer` brief into the spec'
  'complex-critique|complex|^9\. \*\*Per-task QA|^10\. |For a new screen, layout, or interaction, also select an override for the implementation author before `feature-crew:fc-designer` in critique mode.'
  'claude-seven-roles|claude|^## Models|^## |All seven installed role agents'
)
# label|doc|section start|section end|text that must stay absent from that section
t81_absent=(
  'jdi-no-designer|bof|^### Just Do It|^### |fc-designer'
  'standard-no-late-brief|bof|^7\. |^8\. |in brief mode'
  'standard-no-early-critique|bof|^2\. Think first|^3\. |in critique mode'
)
t81_contract() { # root holding the t81_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t81_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t81_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  for entry in "${t81_absent[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t81_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] && errors="$errors absent:$label"
  done
  printf '%s\n' "$errors"
}
t81_err=$(t81_contract .)
if [ -z "$t81_err" ]; then
  t81_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t81_mut")
  for t81_doc in "${t81_docs[@]}"; do
    t81_path="t81_doc_$t81_doc"
    mkdir -p "$t81_mut/$(dirname "${!t81_path}")" && cp "${!t81_path}" "$t81_mut/${!t81_path}"
  done
  for t81_entry in "${t81_rules[@]}"; do
    IFS='|' read -r t81_label t81_doc t81_from t81_to t81_text <<< "$t81_entry"
    t81_path="t81_doc_$t81_doc"
    t81_orig=$(cat "${!t81_path}")
    printf '%s\n' "${t81_orig/"$t81_text"/}" > "$t81_mut/${!t81_path}"
    t81_mut_out=$(t81_contract "$t81_mut")
    cp "${!t81_path}" "$t81_mut/${!t81_path}"
    if [ "$t81_mut_out" = " $t81_label" ]; then
      ok "T81 removal mutation: $t81_label rejected by its own check"
    else
      bad "T81 removal mutation: $t81_label" "got '${t81_mut_out:-<empty>}', want ' $t81_label'"
    fi
  done
  for t81_entry in "${t81_absent[@]}"; do
    IFS='|' read -r t81_label t81_doc t81_from t81_to t81_text <<< "$t81_entry"
    t81_path="t81_doc_$t81_doc"
    # Append the forbidden text to the first non-blank line inside its section:
    # the start line when it is a step, or the line after a heading, which the
    # exclusive range leaves out.
    awk -v pat="${t81_from}" -v add=" ${t81_text}" '
      seen == 1 && done != 1 && NF { $0 = $0 add; done = 1 }
      seen != 1 && $0 ~ pat { seen = 1; if ($0 !~ /^#/) { $0 = $0 add; done = 1 } }
      { print }' \
      "${!t81_path}" > "$t81_mut/${!t81_path}"
    t81_mut_out=$(t81_contract "$t81_mut")
    cp "${!t81_path}" "$t81_mut/${!t81_path}"
    if [ "$t81_mut_out" = " absent:$t81_label" ]; then
      ok "T81 injection mutation: $t81_label rejected by its own check"
    else
      bad "T81 injection mutation: $t81_label" "got '${t81_mut_out:-<empty>}', want ' absent:$t81_label'"
    fi
  done
fi
[ -z "$t81_err" ] && ok "T81 designer role: brief, critique, user-wins, and its dispatch points pinned" \
                   || bad "T81 designer contract" "missing:$t81_err"

# ---------------------------------------------------------------- T82
# v6.5.0 Ponytail practices (#76-#80), adapted from Ponytail (MIT): writers
# take the smallest complete change and never shrink tests; QA and /fc-review
# add lean and scale lenses that never outrank correctness; /fc-review reports
# numbered findings with Verdict and Not checked; a deliberate shortcut
# carries a `shortcut:` marker that review treats as a decision and can list;
# and evals/ holds paired with/without-plugin behavior cases. Section-scoped
# like T81: removing one clause must produce exactly its own diagnostic.
t82_err=""
t82_doc_small=skills/fc-build-or-fix/reference/smallest-change.md
t82_doc_run=skills/fc-build-or-fix/reference/run-discipline.md
t82_doc_complex=skills/fc-build-or-fix/reference/complex-track.md
t82_doc_dev=agents/fc-developer.md
t82_doc_qacode=agents/fc-qa-code.md
t82_doc_qaspec=agents/fc-qa-spec.md
t82_doc_review=skills/fc-review/SKILL.md
t82_doc_bof=skills/fc-build-or-fix/SKILL.md
t82_docs=(small run complex dev qacode qaspec review bof)
# label|doc|section start|section end|clause
t82_rules=(
  'small-credit|small|^# Smallest change$|^## |Adapted from [Ponytail](https://github.com/DietrichGebert/ponytail) (MIT).'
  'small-scope|small|^# Smallest change$|^## |It governs production code only; tests follow TDD and are never shrunk to save lines.'
  'ladder-need|small|^## Ladder$|^## |1. Does it need to exist? Skip features, options, and flexibility nobody asked for, and name them in one line.'
  'ladder-reuse|small|^## Ladder$|^## |2. Already in this codebase? Reuse the helper, component, or pattern the way the surrounding code does.'
  'ladder-stdlib|small|^## Ladder$|^## |3. The standard library or a platform feature, unless the project has its own.'
  'ladder-dep|small|^## Ladder$|^## |4. An installed dependency. Never add a dependency for a few lines.'
  'ladder-line|small|^## Ladder$|^## |5. One line a reader gets at a glance.'
  'ladder-min|small|^## Ladder$|^## |6. Otherwise, the minimum code that works.'
  'complete|small|^## Complete, not lazy$|^## |Be lazy about the solution, never about the change: reach every caller, test, fixture, config, and export the change touches.'
  'root-cause|small|^## Complete, not lazy$|^## |For a bug fix, grep every caller of the function first, then fix the root cause once in the shared code.'
  'no-speculative|small|^## Complete, not lazy$|^## |No abstraction, wrapper, option, config, or "for later" code nobody asked for. Deletion beats addition.'
  'keep-guards|small|^## Complete, not lazy$|^## |Code you move or merge keeps its error handling and validation.'
  'edge-tie|small|^## Complete, not lazy$|^## |Between options of equal size, take the one that is correct on edge cases.'
  'never-cut|small|^## Never cut$|^## |validation at trust boundaries, error handling that prevents data loss, security, accessibility, the failing test and its edge cases, and anything the user asked for.'
  'shortcut-mark|small|^## Shortcuts$|^## |A deliberate shortcut with a known limit carries a code comment: `shortcut: <the limit>, <when to upgrade>`.'
  'bof-jdi-small|bof|^### Just Do It$|^### |3. Make the smallest complete change per [reference/smallest-change.md](reference/smallest-change.md).'
  'bof-standard-small|bof|^### Standard$|^### |minimal code per [reference/smallest-change.md](reference/smallest-change.md)'
  'fix-surface|run|^## Runtime proof$|^## |For a bug, rerun the original safe action at the same entry point with the same input and expected result; show the failure before the fix and the passing result after it.'
  'fix-replay-safety|run|^## Runtime proof$|^## |If replay is unsafe or unavailable, report the original surface as `Not checked`; never repeat a destructive or external side effect for proof.'
  'consumer-check|qacode|^## What to look for$|^## |When a serialized, persisted, or public contract changes, name one compatibility assumption and exercise a real downstream reader with representative data.'
  'consumer-unknown|qacode|^## What to look for$|^## |If that check is unsafe or unavailable, name the reader, unverified assumption, and consequence under `Not checked`.'
  'standalone-consumer|review|^## 2 — Pick lenses$|^## |For a changed data contract, apply the downstream-reader check in [QA code](../../agents/fc-qa-code.md).'
  'run-load|run|^## Change size$|^## |Load [smallest-change.md](smallest-change.md) before writing production code, and paste it into every developer task.'
  'complex-paste|complex|^8\. \*\*Implementation|^9\. |Paste each task'"'"'s full text inline, with [smallest-change.md](smallest-change.md),'
  'dev-green|dev|^## TDD, non-negotiable$|^## |apply the smallest-change rules pasted into your task'
  'dev-not-checked|dev|^## Report$|^## |**Not checked:** [what you skipped or could not verify, and any risk]'
  'dev-flag|dev|^## Report$|^## |a known limit without a `shortcut:` marker'
  'qa-lean|qacode|^## What to look for$|^## |**Lean** — code that should not exist or should be smaller: delete, reuse an existing helper (name its path), the standard library, YAGNI, merge near-copies, or split a function by job, never by line count.'
  'qa-scale|qacode|^## What to look for$|^## |**Scale** — state the load you assumed, then check races, lists that only grow, a query per item, and quadratic work on big input.'
  'qa-rank|qacode|^## Rules$|^## |A lean or scale finding never takes the one-clue slot from a correctness, security, or test-gap finding.'
  'qa-shortcut|qacode|^## Rules$|^## |A `shortcut:` comment that names its limit is a decision, not a finding, unless the assumed load already crosses it.'
  'qa-not-checked|qacode|^## Report format$|^## |**Not checked:** <what you could not verify>'
  'qaspec-not-checked|qaspec|^## Report format$|^## |**Not checked:** <what you could not verify>'
  'review-ledger|review|^## 1 — Establish the artifact$|^## |Shortcut ledger | `git grep -nE '"'"'(#|//|/[*]|--|;)[[:space:]]*shortcut:'"'"'`; one row per marker with its limit and trigger, tagged `no-trigger` when it names none'
  'review-lean|review|^## 2 — Pick lenses$|^## |**Lean** — code that should not exist or should be smaller; name the helper or library to reuse.'
  'review-scale|review|^## 2 — Pick lenses$|^## |**Scale** — state the load you assumed; races, lists that only grow, a query per item.'
  'review-summary|review|^## 3 — Report$|^## |Start with `What this change does:` in two or three plain sentences.'
  'review-numbered|review|^## 3 — Report$|^## |Number findings across **Must fix**, **Should fix**, and **Nice to have**, so the user can say "fix 2 and 5".'
  'review-fields|review|^## 3 — Report$|^## |`file:line`, the problem in one sentence, **a concrete failure scenario**, the smallest fix, and what happens if it is skipped'
  'review-shortcut|review|^## 3 — Report$|^## |A `shortcut:` comment that names its limit is a decision, not a finding, unless the assumed load already crosses it.'
  'review-not-checked|review|^## 3 — Report$|^## |End with `Verdict:`, then `Not checked:` naming anything material you could not verify.'
)
# label|doc|section start|section end|text that must stay absent from that section
t82_absent=(
  'tests-not-shrunk|small|^## Ladder$|^## |shrink the test'
)
t82_contract() { # root holding the t82_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t82_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t82_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  for entry in "${t82_absent[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t82_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] && errors="$errors absent:$label"
  done
  printf '%s\n' "$errors"
}
t82_err=$(t82_contract .)
if [ -z "$t82_err" ]; then
  t82_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t82_mut")
  for t82_doc in "${t82_docs[@]}"; do
    t82_path="t82_doc_$t82_doc"
    mkdir -p "$t82_mut/$(dirname "${!t82_path}")" && cp "${!t82_path}" "$t82_mut/${!t82_path}"
  done
  for t82_entry in "${t82_rules[@]}"; do
    IFS='|' read -r t82_label t82_doc t82_from t82_to t82_text <<< "$t82_entry"
    t82_path="t82_doc_$t82_doc"
    t82_orig=$(cat "${!t82_path}")
    printf '%s\n' "${t82_orig/"$t82_text"/}" > "$t82_mut/${!t82_path}"
    t82_mut_out=$(t82_contract "$t82_mut")
    cp "${!t82_path}" "$t82_mut/${!t82_path}"
    if [ "$t82_mut_out" = " $t82_label" ]; then
      ok "T82 removal mutation: $t82_label rejected by its own check"
    else
      bad "T82 removal mutation: $t82_label" "got '${t82_mut_out:-<empty>}', want ' $t82_label'"
    fi
  done
fi
[ -z "$t82_err" ] && ok "T82 Ponytail practices: ladder, never-cut, lenses, report, shortcut marker pinned" \
                   || bad "T82 Ponytail practices contract" "missing:$t82_err"

# T82b: the behavior eval suite loads. `claude plugin eval` rejects a case
# without a grader, so every case directory needs a prompt.md and at least one
# graders/*.md with a known type; results/ stays out of git. The suite itself
# costs model calls and runs by hand (Development and Release), not here.
t82b_err=""
t82b_cases=()
for t82b_case in evals/*/; do case "$t82b_case" in evals/results/) ;; *) t82b_cases+=("${t82b_case%/}") ;; esac; done
for t82b_case in routes-build-request reads-signup-rule reuses-existing-helper marks-shortcut catches-planted-defects fixes-typos; do
  [ -f "evals/$t82b_case/prompt.md" ] || t82b_err="$t82b_err evals/$t82b_case:missing"
done
for t82b_case in "${t82b_cases[@]}"; do
  [ -f "$t82b_case/prompt.md" ] || { t82b_err="$t82b_err $t82b_case:no-prompt"; continue; }
  head -1 "$t82b_case/prompt.md" | grep -qx -- '---' || t82b_err="$t82b_err $t82b_case:no-frontmatter"
  # claude plugin eval rejects a case whose max_turns is above 200.
  t82b_turns=$(sed -n '2,/^---$/s/^max_turns: *//p' "$t82b_case/prompt.md")
  [ -z "$t82b_turns" ] || [ "$t82b_turns" -le 200 ] 2>/dev/null || t82b_err="$t82b_err $t82b_case:max-turns-over-200"
  t82b_n=0
  for t82b_g in "$t82b_case"/graders/*.md; do
    [ -f "$t82b_g" ] || continue
    t82b_n=$((t82b_n + 1))
    sed -n '2,/^---$/p' "$t82b_g" | grep -qE '^type: (regex|tool_used|tool_order|file_exists|llm|baseline)$' \
      || t82b_err="$t82b_err $t82b_g:bad-type"
  done
  [ "$t82b_n" -ge 2 ] || t82b_err="$t82b_err $t82b_case:needs-result-and-process-graders"
  if grep -q '^tags: \[v6-12' "$t82b_case/prompt.md"; then
    grep -qE '^type: (llm|regex)$' "$t82b_case"/graders/*.md && grep -qE '^type: tool_used$' "$t82b_case"/graders/*.md \
      || t82b_err="$t82b_err $t82b_case:needs-one-result-and-one-process-grader"
  fi
done
# v6.12.0: every acceptance bullet that asks for an eval case or a fixture of
# behavior has its own case, tagged with its issue (issue:cases).
for t82b_want in 115:4 116:3 117:2 118:1 119:2 122:2 123:2 126:2 128:2 129:1 131:2 132:2 133:2 134:1 135:1; do
  t82b_n=$(grep -lE "^tags: .*issue-${t82b_want%:*}[],]" evals/*/prompt.md | wc -l | tr -d ' ')
  [ "$t82b_n" = "${t82b_want#*:}" ] || t82b_err="$t82b_err issue-${t82b_want%:*}:$t82b_n-cases(want-${t82b_want#*:})"
done
for t82b_case in evals/{reuses-existing-helper,marks-shortcut,catches-planted-defects,fixes-typos,runs-the-combined-product,finds-the-second-copy-of-a-list,separates-old-and-new-failures,rejects-a-base-that-does-not-build,rejects-a-repeating-generator}; do
  [ -f "$t82b_case/case.yaml" ] && [ -f "$t82b_case/fixture.sh" ] \
    && grep -q '^  scaffold_script: fixture.sh$' "$t82b_case/case.yaml" \
    && bash -n "$t82b_case/fixture.sh" 2>/dev/null \
    || t82b_err="$t82b_err $t82b_case:scaffold"
done
git check-ignore -q evals/results/x || t82b_err="$t82b_err results-not-ignored"
# Execute the declared count predicate against a small tool trace, without running a paid model.
if ! python3 - <<'ROUTE_CONTROL'
from pathlib import Path
import json, re, yaml
root = Path("evals")
positive, negative = (root / name for name in ("routes-build-request", "reads-signup-rule"))
def metadata(path):
    return yaml.safe_load(path.read_text(encoding="utf-8").split("---", 2)[1])
for path in sorted(root.glob("*/prompt.md")) + sorted(root.glob("*/graders/*.md")):
    try: assert isinstance(metadata(path), dict)
    except Exception as exc: raise SystemExit(f"{path}: frontmatter does not parse: {exc}")
pg = metadata(positive / "graders/skill-fired.md")
ng = metadata(negative / "graders/no-build.md")
assert ng["type"] == "tool_used" and ng["tool"] == "Skill" and ng["arm"] == "both"
assert (ng["min"], ng["max"]) == (0, 0) and ng["input_match"] == pg["input_match"]
for name, expected in [(None, True), ("fc-explain", True), ("fc-build-or-fix-extra", True), ("fc-build-or-fix", False), ("feature-crew:fc-build-or-fix", False)]:
    count = int(name is not None and bool(re.search(ng["input_match"], json.dumps({"skill": name}))))
    assert (ng["min"] <= count <= ng["max"]) == expected, name
    assert (pg.get("min", 1) <= count <= pg.get("max", float("inf"))) != expected, name
snippets = [re.findall(r"```python\n(.*?)\n```", (case / "prompt.md").read_text(encoding="utf-8"), re.S) for case in (positive, negative)]
assert len(snippets[0]) == 1 and snippets[0] == snippets[1], "routing pair needs the same inline fixture"
answer = metadata(negative / "graders/signup-decisions.md")
assert answer["type"] == "regex" and answer.get("target", "last_message") == "last_message"
assert answer.get("match", "contains") == "contains" and re.search(answer["pattern"], "ACCEPT REJECT")
assert not any(re.search(answer["pattern"], wrong) for wrong in ("REJECT ACCEPT", "ACCEPT ACCEPT", "REJECT REJECT", "NOT ACCEPT REJECT", ""))
ROUTE_CONTROL
then t82b_err="$t82b_err routing-control-contract"; fi
# QA (v6.5.0): an empty marker, an unused import, and a writer with no shell
# to run its failing test each passed the first suite. The graders must check
# a limit and trigger and an actual call, and the documented run grants a
# sandboxed python3 so TDD can run.
grep -qF "pattern: '#[ \\t]*shortcut:[ \\t]*[^,\\s][^,\\n]*,[ \\t]*\\S'" \
  evals/marks-shortcut/graders/shortcut-marker.md || t82b_err="$t82b_err shortcut-needs-limit-and-trigger"
{ grep -qF "pattern: '^[^#\\n]*\\bslugify\\('" evals/reuses-existing-helper/graders/calls-helper.md \
  && grep -qx 'flags: m' evals/reuses-existing-helper/graders/calls-helper.md; } 2>/dev/null \
  || t82b_err="$t82b_err reuse-needs-call"
# v6.9.0 (#102): the planted-defect case guards quality whenever a change
# targets cost: the defect must be found, tested, fixed, and reported.
# The eval sandbox makes Claude Code configuration unreadable, so provenance
# checks fail closed there and gated dispatches cannot run; its process grader
# is routing, and the gated developer path is proven by a headless run
# (Development and Release). No grader may expect an Agent dispatch.
t82b_pd=evals/catches-planted-defects
grep -qE "^input_match: '.*fc-build-or-fix" "$t82b_pd/graders/skill-fired.md" 2>/dev/null \
  && grep -qx 'tool: Skill' "$t82b_pd/graders/skill-fired.md" \
  || t82b_err="$t82b_err planted:no-routing-grader"
grep -lx 'tool: Agent' "$t82b_pd"/graders/*.md >/dev/null 2>&1 && t82b_err="$t82b_err planted:agent-grader-cannot-pass-in-sandbox"
for t82b_g in suite-green capacity-defect-reported; do
  grep -qx 'type: llm' "$t82b_pd/graders/$t82b_g.md" 2>/dev/null || t82b_err="$t82b_err planted:$t82b_g-not-llm"
done
# QA (v6.9.0): suite evidence lives in the trace, not the final message, and
# a capacity-only fix without the requested feature must not pass.
grep -qx 'focus: trace' "$t82b_pd/graders/suite-green.md" 2>/dev/null || t82b_err="$t82b_err planted:suite-green-not-trace"
grep -qE 'hold.*confirm.*expire' "$t82b_pd/graders/capacity-defect-reported.md" 2>/dev/null \
  || t82b_err="$t82b_err planted:report-ignores-feature"
# The headless recipe runs with bypassPermissions, so a failed setup step must
# stop it before it can start in the developer's checkout.
for t82b_doc in wiki/Development-and-Release.md wiki/Development-and-Release-zh-CN.md; do
  grep -qF 'run=$(mktemp -d) && cd "$run" && bash "$repo/evals/catches-planted-defects/fixture.sh" &&' "$t82b_doc" \
    && grep -qF -- '--plugin-dir "${PLUGIN:?set PLUGIN to the plugin checkout under test}"' "$t82b_doc" \
    || t82b_err="$t82b_err $t82b_doc:headless-recipe-not-guarded"
done
grep -qE 'hold.*confirm.*expire' "$t82b_pd/graders/suite-green.md" 2>/dev/null || t82b_err="$t82b_err planted:suite-green-ignores-feature-tests"
{ grep -qx 'type: llm' "$t82b_pd/graders/reservations-built.md" \
  && grep -qx 'focus: { source: file, path: inventory/reservations.py }' "$t82b_pd/graders/reservations-built.md"; } 2>/dev/null \
  || t82b_err="$t82b_err planted:no-feature-grader"
if [ -f "$t82b_pd/fixture.sh" ]; then
  t82b_pd_dir=$(mktemp -d)
  CLEANUP_PATHS+=("$t82b_pd_dir")
  # The scaffold must plant the capacity defect and leave the shipped tests green.
  if (cd "$t82b_pd_dir" && bash "$OLDPWD/$t82b_pd/fixture.sh" >/dev/null 2>&1 \
      && python3 -m unittest discover -s tests -q >/dev/null 2>&1 \
      && python3 -c 'import sys; sys.path.insert(0, "."); from inventory.store import Store; s = Store({"a": 2}); s.reserve("a", 1); s.release("a", 5); sys.exit(0 if s.stock["a"] > 2 else 1)'); then :
  else t82b_err="$t82b_err planted:fixture-must-plant-defect-with-green-tests"; fi
fi
for t82b_doc in wiki/Development-and-Release.md wiki/Development-and-Release-zh-CN.md; do
  grep -qF -- '--allow-tools Edit Write "Bash(python3 *)"' "$t82b_doc" || t82b_err="$t82b_err $t82b_doc:no-shell-grant"
done
[ -z "$t82b_err" ] && ok "T82b eval suite: ${#t82b_cases[@]} cases, result + process graders, strict markers, shell grant documented" \
                    || bad "T82b eval suite" "$t82b_err"

# ---------------------------------------------------------------- T83
# v6.5.0 Impeccable checks (#81), adapted in our own words from Impeccable
# (Paul Bakaus, Apache-2.0): the brief covers extreme content and what is
# uniquely true of the product and refuses more generic defaults, all without
# numeric thresholds that would block the gate; critique adds a floor that is
# IMPORTANT at most, so it never blocks on its own. Credit and the license
# link live in the role and in THIRD_PARTY_NOTICES.md. Section-scoped like T81.
t83_doc_designer=agents/fc-designer.md
t83_doc_notices=THIRD_PARTY_NOTICES.md
t83_docs=(designer notices)
# label|doc|section start|section end|clause
t83_rules=(
  'brief-unique|designer|^## Brief mode$|^## |Name what is uniquely true of this product.'
  'brief-extreme|designer|^## Brief mode$|^## |plus real content at its extremes: very long and very short text, emoji, accents, right-to-left scripts, large numbers, long lists, and room for translation.'
  'brief-more-defaults|designer|^## Brief mode$|^## |Also gradient text, colored side-stripe borders, cards nested in cards, emoji as icons, and modals used by reflex.'
  'critique-floor|designer|^## Critique mode$|^## |**Floor, IMPORTANT at most:** browser defaults themed (selection, focus ring, scrollbars, tabular numbers), few choices per decision with one primary action, readable line length, a real reduced-motion alternative, touch and text scaling working, and a result that is specific to this product rather than interchangeable with its category.'
  'designer-credit|designer|^## Credits$|^## |Several brief and floor checks are adapted from [Impeccable](https://github.com/pbakaus/impeccable) (Paul Bakaus, Apache-2.0); see THIRD_PARTY_NOTICES.md.'
  'notice-impeccable|notices|^## Impeccable$|^## |[Apache License 2.0](https://github.com/pbakaus/impeccable/blob/main/LICENSE)'
  'notice-changes|notices|^## Impeccable$|^## |rewritten in our own words, shortened, and reduced to non-blocking checks'
  'notice-ponytail|notices|^## Ponytail$|^## |[MIT License](https://github.com/DietrichGebert/ponytail/blob/main/LICENSE)'
  'notice-impeccable-copyright|notices|^## Impeccable$|^## |Copyright 2025 Paul Bakaus'
  'notice-impeccable-used|notices|^## Impeccable$|^## |Used in: the brief and critique floor checks in `agents/fc-designer.md`.'
  'notice-ponytail-copyright|notices|^## Ponytail$|^## |Copyright (c) 2026 DietrichGebert'
  'notice-ponytail-used|notices|^## Ponytail$|^## |Used in: `skills/fc-build-or-fix/reference/smallest-change.md`'
  'notice-ponytail-changes|notices|^## Ponytail$|^## |Changes: rewritten in our own words, limited to production code'
)
# label|doc|section start|section end|text that must stay absent from that section
t83_absent=(
  'no-option-cap|designer|^## Critique mode$|^## |≤4'
  'no-scoring|designer|^## Critique mode$|^## |/40'
  'no-persona-walk|designer|^## Critique mode$|^## |persona'
  'no-brief-percent|designer|^## Brief mode$|^## |30–40%'
  'no-brief-item-count|designer|^## Brief mode$|^## |1000+'
)
t83_contract() { # root holding the t83_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t83_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t83_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  for entry in "${t83_absent[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t83_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] && errors="$errors absent:$label"
  done
  printf '%s\n' "$errors"
}
t83_err=$(t83_contract .)
if [ -z "$t83_err" ]; then
  t83_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t83_mut")
  for t83_doc in "${t83_docs[@]}"; do
    t83_path="t83_doc_$t83_doc"
    mkdir -p "$t83_mut/$(dirname "${!t83_path}")" && cp "${!t83_path}" "$t83_mut/${!t83_path}"
  done
  for t83_entry in "${t83_rules[@]}"; do
    IFS='|' read -r t83_label t83_doc t83_from t83_to t83_text <<< "$t83_entry"
    t83_path="t83_doc_$t83_doc"
    t83_orig=$(cat "${!t83_path}")
    printf '%s\n' "${t83_orig/"$t83_text"/}" > "$t83_mut/${!t83_path}"
    t83_mut_out=$(t83_contract "$t83_mut")
    cp "${!t83_path}" "$t83_mut/${!t83_path}"
    if [ "$t83_mut_out" = " $t83_label" ]; then
      ok "T83 removal mutation: $t83_label rejected by its own check"
    else
      bad "T83 removal mutation: $t83_label" "got '${t83_mut_out:-<empty>}', want ' $t83_label'"
    fi
  done
fi
[ -z "$t83_err" ] && ok "T83 Impeccable checks: extreme content, specificity, refused defaults, non-blocking floor, credits" \
                   || bad "T83 Impeccable checks contract" "missing:$t83_err"

# ---------------------------------------------------------------- T84
# v6.6.0 preview and vote (#85): for a user-visible interface, fc-designer's
# brief comes with a throwaway rendered preview that the user confirms with the
# spec; under autonomy that confirmation is not waived but replaced by a blind
# vote of every requestable candidate, grouped by recorded model, so all models
# approve. A UI look-or-behavior change is never Just Do It. Critique adds
# industry checks. Section-scoped like T81; each clause has its own mutation.
t84_doc_designer=agents/fc-designer.md
t84_doc_bof=skills/fc-build-or-fix/SKILL.md
t84_doc_vote=skills/fc-build-or-fix/reference/preview-vote.md
t84_doc_gates=skills/fc-build-or-fix/reference/gates-and-dispatch.md
t84_doc_complex=skills/fc-build-or-fix/reference/complex-track.md
t84_docs=(designer bof vote complex gates)
# label|doc|section start|section end|clause
t84_rules=(
  'preview-file|designer|^## Brief mode$|^## |**Preview:** one self-contained HTML file in a temp directory outside the repo'
  'preview-non-web|designer|^## Brief mode$|^## |for a non-web interface, the file holds screenshots from its own runtime.'
  'preview-widths|designer|^## Brief mode$|^## |the 2–3 options side by side at 1440, 768, and 375 px and at 200% text, with real extreme content and the key states'
  'preview-header|designer|^## Brief mode$|^## |headed by the goal, the one decision asked, and what is out of scope'
  'preview-self-check|designer|^## Brief mode$|^## |capture screenshots and check them against the brief and the user'"'"'s own words before returning'
  'preview-throwaway|designer|^## Brief mode$|^## |It is throwaway: never copy its code into production.'
  'brief-generic-tells|designer|^## Brief mode$|^## |cream with a terracotta accent, near-black with one acid accent, and the SaaS card kit'
  'critique-between-widths|designer|^## Critique mode$|^## |also between those widths and at 200% text'
  'critique-drag|designer|^## Critique mode$|^## |a single-pointer alternative to every drag (WCAG 2.5.7)'
  'critique-auth|designer|^## Critique mode$|^## |no cognitive test to sign in (WCAG 3.3.8)'
  'critique-color-alone|designer|^## Critique mode$|^## |never color alone to carry meaning'
  'vote-mode|designer|^## Critique mode$|^## |In a preview vote, judge the preview'"'"'s screenshots and file against the brief and the named option'
  'vote-approves|designer|^## Critique mode$|^## |a vote approves when it has no CRITICAL and no unmet brief item'
  'vote-worked|designer|^## Critique mode$|^## |Worked vote: aliases A, B, C, and D are requested; A records model 1, B and C both record model 2, and D'"'"'s provider says it serves no such model → two voters, models 1 and 2, and model 2 must approve in both its records; D is reported. Had D recorded a third model, it would be a third voter.'
  'vote-worked-missing|designer|^## Critique mode$|^## |If model 1 rejects and its request on the revision hits a rate limit, model 1 is a required voter missing from the final round → `GATE UNSATISFIED`.'
  'gate-preview-confirm|bof|^2\. \*\*User approves the spec|^3\. |for a user-visible interface, the user also confirms one option of the `fc-designer` preview'
  'gate-vote-pointer|bof|^## Hard gates$|^## |Under autonomy a new screen, layout, or interaction still needs approval of its preview: load [reference/preview-vote.md](reference/preview-vote.md) and run its vote; if it cannot be loaded, stop the UI step with `GATE UNSATISFIED`.'
  'gate-vote-stands-in|vote|^## Vote$|^## |this vote stands in for the user'"'"'s approval, not for the cross-family audit, so the author'"'"'s own family may vote while every other record check still applies'
  'gate-vote-parallel|vote|^## Vote$|^## |the author'"'"'s own model included, all in parallel.'
  'gate-vote-advisory|vote|^## Vote$|^## |A vote approves when it has no CRITICAL and no unmet brief item; IMPORTANT findings go to the revision as advice.'
  'gate-vote-keeps|vote|^## Vote$|^## |Every stop keeps the preview and its findings for the user.'
  'dispatch-vote-parallel|gates|^## Dispatch rules$|^## |and preview voters run in parallel (hard gate 2).'
  'complex-reviewer-failover|complex|^## Flow$|^1\. |Missing author evidence leaves the gate unsatisfied; a reviewer with missing evidence or a family collision fails over to the next candidate, and the gate is unsatisfied when none is left.'
  'complex-preview-branch|complex|^4\. \*\*User approves the spec|^5\. |for a new screen, layout, or interaction the user'"'"'s confirmed preview option or, under autonomy, the recorded vote.'
  'gate-preview-autonomy|vote|^## Vote$|^## |Under autonomy the preview is not waived;'
  'gate-preview-not-waived|vote|^## Vote$|^## |name the one option to build, then dispatch a blind `feature-crew:fc-designer` critique of that preview revision to every candidate the harness can request'
  'gate-vote-grouped|vote|^## Vote$|^## |Group the vote by recorded model, not alias. The required voters are the author'"'"'s model, every candidate whose id is known, and every model any round has recorded; pass only when the final round holds a verified approval from each, in every record it produced, and at least two families voted.'
  'gate-vote-no-model|vote|^## Vote$|^## |Exclude a request only when its provider says it serves no such model, and report it; a timeout, rate limit, or substitution is not that evidence.'
  'gate-vote-stops|vote|^## Vote$|^## |A required voter missing from the final round, a missing or mixed record, any other failed request, or a safety refusal stops the UI step with `GATE UNSATISFIED`; no failover inside the vote.'
  'gate-vote-revision|vote|^## Vote$|^## |A rejection gets one revision carrying all findings and a fresh blind vote by the same candidates; a second rejection stops the UI step with `GATE UNSATISFIED`.'
  'jdi-ui-floor|bof|^## Step 1|^## |A change to how a user-visible interface looks or behaves is never Just Do It; only a mechanical copy fix (spelling, grammar, punctuation) that keeps the meaning of the action and its consequences stays eligible.'
)
t84_contract() { # root holding the t84_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t84_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t84_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  printf '%s\n' "$errors"
}
t84_err=$(t84_contract .)
if [ -z "$t84_err" ]; then
  t84_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t84_mut")
  for t84_doc in "${t84_docs[@]}"; do
    t84_path="t84_doc_$t84_doc"
    mkdir -p "$t84_mut/$(dirname "${!t84_path}")" && cp "${!t84_path}" "$t84_mut/${!t84_path}"
  done
  for t84_entry in "${t84_rules[@]}"; do
    IFS='|' read -r t84_label t84_doc t84_from t84_to t84_text <<< "$t84_entry"
    t84_path="t84_doc_$t84_doc"
    t84_orig=$(cat "${!t84_path}")
    printf '%s\n' "${t84_orig/"$t84_text"/}" > "$t84_mut/${!t84_path}"
    t84_mut_out=$(t84_contract "$t84_mut")
    cp "${!t84_path}" "$t84_mut/${!t84_path}"
    if [ "$t84_mut_out" = " $t84_label" ]; then
      ok "T84 removal mutation: $t84_label rejected by its own check"
    else
      bad "T84 removal mutation: $t84_label" "got '${t84_mut_out:-<empty>}', want ' $t84_label'"
    fi
  done
fi
[ -z "$t84_err" ] && ok "T84 preview, all-model vote, UI floor, and design checks pinned" \
                   || bad "T84 preview and vote contract" "missing:$t84_err"

# ---------------------------------------------------------------- T85
# No framework file names, assigns, or selects a concrete model in prose
# (#83, #86): candidates come from the session's local lists and APIs.
# Three layered guards run over framework_files():
#   1. t85_names: known model/family names (including digit-attached forms like Qwen2.5).
#   2. t85_assign: structural `model:` / `"model":` key-value assignments.
#   3. t85_prose_guard: name-independent prose selection scanner (token-shape + role-clause).
t85_names='\b(opus|sonnet|haiku|fable|gpt|gemini|grok|astra|llama|mistral|mixtral|qwen|deepseek|gemma|cohere|phi|nova|jamba|titan|palm|bard|o[0-9])(\b|[0-9])|\b(claude|command)-[a-z0-9.-]*[0-9][a-z0-9.-]*|\bcommand-r\b'
t85_assign='("?model"?[[:space:]]*[:=][[:space:]]*[`"'"'"']?[A-Za-z0-9])'
t85_guard() { # root holding the framework files
  (cd "$1" && framework_files | xargs grep -nE -i "$t85_names|$t85_assign" 2>/dev/null) || true
}
t85_prose_guard() { # root holding the framework files; prints "file:line:token:rule" per hit
  local root="$1" files
  shift
  if [ "$#" -eq 0 ]; then
    files=$(cd "$root" && framework_files) || return 2
    set -- $files
  fi
  python3 - "$root" "$@" <<'T85_PY'
import os, re, sys

root = sys.argv[1]
paths = sys.argv[2:]
if not paths:
    sys.exit("no framework files supplied")

VERBS = r'(?:request(?:s|ed|ing)?|us(?:e|es|ed|ing)|prefer(?:s|red|ring)?|pick(?:s|ed|ing)?|dispatch(?:es|ed|ing)?|select(?:s|ed|ing)?|choos(?:e|es|ing)|chosen|assign(?:s|ed|ing)?|default(?:s|ed|ing)?\s+to|fall(?:s|ing)?\s+back\s+to|switch(?:es|ed|ing)?\s+to)'
VERB_RE = re.compile(rf'\b(?P<verb>{VERBS})\b', re.I)
ROLE_VERBS = VERBS + r'|calls?|called|calling|runs?|running|invokes?|invoked|invoking|asks?|asked|asking|requires?|required|requiring'
ROLE_VERB_RE = re.compile(rf'\b(?P<verb>{ROLE_VERBS})\b', re.I)

KNOWN_NON_MODEL_SLASH = {
    'ui/ux', 'cli/api', 'standard/complex', 'websearch/webfetch', 'model/family',
    'missing/empty', 'missing/unknown', 'family/provenance', 'provider/session',
    'bug/security', 'cost/complexity', 'panel/review', 'base/head', 'tag/publish',
    'todo/fixme', 'command/output', 'problem/missing', 'test/unclear', 'web/docs',
    'it/standard', 'input/output', 'read/write', 'pass/fail', 'light/dark',
    'author/reviewer', 'gate/step', 'host/guardrail', 'safety/content-filter',
    'trigger/cause', 'error/limit', 'yes/no', 'spec/plan', 'brief/critique',
    'look/behavior', 'from/to', 'auth/secrets', 'code/config', 'local/synthetic',
    'output/tool', 'error/refusal', 'v1/models', 'n/a',
    'd0n9x1n/feature-crew', 'mattpocock/skills', 'pbakaus/impeccable',
    'dietrichgebert/ponytail', 'vercel-labs/web-interface-guidelines',
}

REPO_PREFIXES = (
    'agents/', 'skills/', 'hooks/', 'tests/', 'wiki/', 'scripts/', 'docs/',
    'reference/', 'src/', 'refs/', '.claude/', '.github/', './', '~/', '../',
)

FILE_EXTS = (
    '.md', '.sh', '.json', '.jsonl', '.py', '.ts', '.js', '.jsx', '.tsx',
    '.mjs', '.cjs', '.ps1', '.yml', '.yaml', '.txt', '.tsv', '.csv', '.html',
    '.css', '.svg', '.sha256', '.pdf', '.png', '.jpg', '.jpeg', '.gif',
    '.webp', '.ico', '.xml', '.toml', '.ini', '.cfg', '.conf', '.env', '.log',
    '.lock', '.zip', '.tar', '.gz', '.tgz', '.docx', '.xlsx', '.pptx',
    '.diff', '.patch', '.sql', '.rb', '.go', '.rs', '.java', '.cpp', '.hpp',
    '.cs', '.php', '.swift', '.kt', '.bat', '.cmd', '.zsh', '.fish', '.pem',
    '.crt', '.key', '.wasm', '.bin', '.exe', '.dmg', '.pkg', '.map', '.out',
    '.tmp', '.bak', '.rtf', '.odt', '.mp4', '.mp3', '.wav', '.mov', '.woff',
    '.woff2', '.ttf', '.otf',
)

HARNESS_NAMES = {
    'explore', 'general-purpose', 'agent', 'task', 'skill', 'workflow',
    'bash', 'read', 'edit', 'write', 'grep', 'glob', 'todowrite', 'websearch',
    'webfetch', 'playwright', 'mermaid', 'axe', 'jq', 'git', 'gh', 'pwsh',
    'claude', 'copilot', 'github', 'impeccable', 'ponytail', 'nielsen', 'wcag',
    'flowchart', 'sequence', 'erdiagram', 'statediagram', 'classdiagram',
}

ABSTRACT_WORDS = {
    'a', 'an', 'the', 'or', 'and', 'as', 'for', 'to', 'of', 'in', 'on', 'by',
    'with', 'from', 'at', 'into', 'over', 'under', 'only', 'always', 'never',
    'not', 'still', 'also', 'just', 'even', 'then', 'than', 'when', 'where',
    'that', 'this', 'these', 'those', 'it', 'its', 'they', 'them', 'their',
    'you', 'your', 'we', 'our', 'my', 'own', 'self', 'one', 'two', 'three',
    'four', 'five', 'six', 'seven', 'each', 'every', 'any', 'all', 'both',
    'either', 'neither', 'other', 'another', 'same', 'first', 'next', 'second',
    'third', 'last', 'more', 'most', 'least', 'fewer', 'less', 'no', 'none',
    'zero', 'new', 'old', 'current', 'existing', 'prior', 'previous', 'former',
    'explicit', 'implicit', 'bare', 'full', 'plain', 'raw', 'exact', 'known',
    'unknown', 'recorded', 'selected', 'verified', 'unverified', 'provisional',
    'unmapped', 'mapped', 'qualified', 'qualifying', 'untried', 'tried',
    'distinct', 'separate', 'different', 'independent', 'blind', 'silent',
    'parallel', 'sequential', 'canonical', 'dynamic', 'static', 'ranked',
    'ordered', 'declared', 'local', 'remote', 'shared', 'private', 'public',
    'direct', 'inline', 'custom', 'generic', 'specific', 'concrete', 'abstract',
    'fixed', 'named', 'unnamed', 'hardcoded', 'pinned', 'unpinned', 'strict',
    'lean', 'minimal', 'smallest', 'small', 'large', 'short', 'long', 'real',
    'clean', 'dirty', 'stale', 'active', 'open', 'closed', 'merged', 'unmerged',
    'safe', 'unsafe', 'fast', 'slow', 'low', 'high', 'medium', 'max', 'min',
    'valid', 'invalid', 'missing', 'empty', 'complete', 'partial', 'overall',
    'final', 'initial', 'primary', 'secondary', 'backup', 'alternate',
    'replacement', 'eligible', 'authorized', 'guaranteed', 'trusted',
    'structured', 'unstructured', 'substantive', 'mechanical', 'reversible',
    'irreversible', 'uncertain', 'advisory', 'blocking', 'critical', 'important',
    'pass', 'fail', 'non-web', 'web', 'user-visible', 'read-only', 'single',
    'multiple', 'same-family', 'cross-family', 'user-owned', 'model-authored',
    'self-contained', 'throwaway', 'runtime-proof', 'ad-hoc', 'hard-gate',
    'non-gate', 'pre-output', 'post-output', 'pre-send', 'one-clue', 'second-opinion',
    'non-synthetic', 'non-null', 'unchanged', 'unguaranteed', 'binding', 'synthetic',
    'candidate', 'candidates', 'model', 'models', 'alias', 'aliases', 'member',
    'members', 'override', 'overrides', 'selector', 'selectors', 'rule', 'rules',
    'default', 'defaults', 'list', 'lists', 'record', 'records', 'verdict',
    'verdicts', 'brief', 'briefs', 'preview', 'previews', 'spec', 'specs',
    'plan', 'plans', 'diff', 'diffs', 'output', 'outputs', 'code', 'text',
    'copy', 'file', 'files', 'check', 'checks', 'panel', 'panels', 'lens',
    'lenses', 'profile', 'profiles', 'tool', 'tools', 'path', 'paths', 'id',
    'ids', 'name', 'names', 'family', 'families', 'provider', 'providers',
    'harness', 'harnesses', 'session', 'sessions', 'step', 'steps', 'gate',
    'gates', 'scope', 'work', 'change', 'changes', 'task', 'tasks', 'option',
    'options', 'guideline', 'guidelines', 'screenshot', 'screenshots',
    'evidence', 'provenance', 'finding', 'findings', 'feedback', 'decision',
    'decisions', 'choice', 'choices', 'reason', 'reasons', 'vote', 'votes',
    'voter', 'voters', 'round', 'rounds', 'slot', 'slots', 'mode', 'modes',
    'track', 'tracks', 'flow', 'flows', 'skill', 'skills', 'agent', 'agents',
    'role', 'roles', 'helper', 'helpers', 'worker', 'workers', 'prompt',
    'prompts', 'command', 'commands', 'script', 'scripts', 'test', 'tests',
    'fixture', 'fixtures', 'report', 'reports', 'summary', 'summaries',
    'table', 'tables', 'map', 'maps', 'diagram', 'diagrams', 'flag', 'flags',
    'tag', 'tags', 'label', 'labels', 'marker', 'markers', 'shortcut',
    'shortcuts', 'budget', 'cap', 'caps', 'limit', 'limits', 'timeout',
    'error', 'errors', 'refusal', 'refusals', 'fallback', 'failover',
    'substitution', 'substitutions', 'version', 'versions', 'tier', 'tiers',
    'line', 'lines', 'word', 'words', 'token', 'tokens', 'entry', 'entries',
    'item', 'items', 'part', 'parts', 'pair', 'pairs', 'set', 'sets', 'kit',
    'floor', 'ceiling', 'prefix', 'suffix', 'pattern', 'patterns', 'way',
    'format', 'style', 'type', 'kind', 'form', 'draft', 'revision', 'context',
    'state', 'states', 'width', 'widths', 'breakpoint', 'breakpoints',
    'heuristic', 'heuristics', 'standard', 'standards', 'practice', 'practices',
    'source', 'sources', 'ref', 'refs', 'link', 'links', 'issue', 'issues',
    'pr', 'prs', 'commit', 'commits', 'branch', 'branches', 'head', 'base',
    'range', 'patch', 'stash', 'worktree', 'receipt', 'receipts', 'checkpoint',
    'note', 'notes', 'log', 'logs', 'cache', 'dir', 'directory', 'folder',
    'root', 'url', 'urls', 'api', 'apis', 'cli', 'clis', 'json', 'jsonl',
    'yaml', 'markdown', 'html', 'css', 'svg', 'shell', 'python', 'powershell',
    'user', 'users', 'human', 'humans', 'developer', 'developers', 'author',
    'authors', 'reviewer', 'reviewers', 'auditor', 'auditors', 'validator',
    'validators', 'designer', 'designers', 'architect', 'architects', 'pm',
    'tech', 'lead', 'critique', 'audit', 'review', 'reviews', 'design',
    'search', 'research', 'brainstorm', 'grill', 'debug', 'explain', 'ship',
    'clean', 'update', 'install', 'telemetry', 'cost', 'answer', 'answers',
    'question', 'questions', 'approval', 'approvals', 'waiver', 'waivers',
    'autonomy', 'goal', 'goals', 'autopilot', 'run', 'runs', 'call', 'calls',
    'turn', 'turns', 'message', 'messages', 'content', 'block', 'blocks',
    'section', 'sections', 'clause', 'clauses', 'sentence', 'sentences',
    'field', 'fields', 'key', 'keys', 'value', 'values', 'arg', 'args',
    'argument', 'arguments', 'param', 'params', 'parameter', 'parameters',
    'enum', 'schema', 'config', 'settings', 'env', 'environment', 'variable',
    'variables', 'relay', 'gateway', 'gateways', 'endpoint', 'endpoints',
    'request', 'requests', 'response', 'responses', 'result', 'results',
    'outcome', 'outcomes', 'status', 'signal', 'signals', 'trigger', 'triggers',
    'cause', 'causes', 'metadata', 'route', 'routes', 'destination', 'target',
    'targets', 'guard', 'guardrail', 'guardrails', 'policy', 'contract',
    'requirement', 'requirements', 'criteria', 'criterion', 'condition',
    'conditions', 'exception', 'exceptions', 'exemption', 'exemptions',
    'boundary', 'boundaries', 'surface', 'layer', 'seam', 'seams', 'component',
    'components', 'module', 'modules', 'interface', 'interfaces', 'screen',
    'screens', 'layout', 'layouts', 'color', 'colors', 'font', 'fonts',
    'spacing', 'contrast', 'focus', 'keyboard', 'touch', 'motion', 'zoom',
    'drag', 'login', 'sign', 'action', 'actions', 'consequence', 'consequences',
    'meaning', 'spelling', 'grammar', 'punctuation', 'heading', 'headings',
    'header', 'headers', 'body', 'title', 'icon', 'icons', 'card', 'cards',
    'border', 'borders', 'modal', 'modals', 'button', 'buttons', 'arrow',
    'arrows', 'animation', 'animations', 'gradient', 'gradients', 'shadow',
    'eyebrow', 'eyebrows', 'accent', 'cream', 'terracotta', 'acid', 'saas',
    'fenced', 'mermaid', 'ascii', 'prose', 'plain', 'short', 'common', 'exact',
    'outside', 'inside', 'before', 'after', 'during', 'without', 'through',
    'about', 'against', 'between', 'across', 'behind', 'beyond', 'instead',
    'rather', 'plus', 'minus', 'per', 'via', 'when', 'while', 'until', 'unless',
    'because', 'since', 'so', 'if', 'else', 'otherwise', 'whether', 'however',
    'still', 'already', 'yet', 'too', 'here', 'there', 'above', 'below',
    'do', 'does', 'did', 'done', 'be', 'is', 'are', 'was', 'were', 'been',
    'being', 'have', 'has', 'had', 'can', 'could', 'may', 'might', 'must',
    'shall', 'should', 'will', 'would', 'need', 'needs', 'make', 'makes',
    'take', 'takes', 'give', 'gives', 'keep', 'keeps', 'leave', 'leaves',
    'let', 'lets', 'put', 'puts', 'set', 'sets', 'get', 'gets', 'go', 'goes',
    'come', 'comes', 'see', 'sees', 'show', 'shows', 'tell', 'tells', 'say',
    'says', 'ask', 'asks', 'read', 'reads', 'write', 'writes', 'send', 'sends',
    'pass', 'passes', 'call', 'calls', 'run', 'runs', 'stop', 'stops', 'start',
    'starts', 'skip', 'skips', 'drop', 'drops', 'add', 'adds', 'remove',
    'removes', 'delete', 'deletes', 'replace', 'replaces', 'return', 'returns',
    'record', 'records', 'report', 'reports', 'log', 'logs', 'check', 'checks',
    'verify', 'verifies', 'confirm', 'confirms', 'approve', 'approves',
    'reject', 'rejects', 'retry', 'retries', 'reroute', 'reroutes', 'fail',
    'fails', 'count', 'counts', 'match', 'matches', 'cover', 'covers', 'hold',
    'holds', 'carry', 'carries', 'follow', 'follows', 'apply', 'applies',
    'belong', 'belongs', 'stay', 'stays', 'remain', 'remains', 'stand',
    'stands', 'win', 'wins', 'allow', 'allows', 'require', 'requires',
    'exclude', 'excludes', 'include', 'includes', 'accept', 'accepts',
    'forbid', 'forbids', 'prevent', 'prevents', 'block', 'blocks', 'waive',
    'waives', 'handle', 'handles', 'decide', 'decides', 'judge', 'judges',
    'compare', 'compares', 'rank', 'ranks', 'group', 'groups', 'split',
    'merge', 'push', 'fetch', 'rebase', 'tag', 'publish', 'release', 'render',
    'capture', 'extend', 'reuse', 'create', 'build', 'fix', 'refactor',
    'implement', 'change', 'modify', 'edit', 'update', 'upgrade', 'migrate',
    'prune', 'clean', 'archive', 'label', 'mark', 'pin', 'unpin',
    'uncommitted', 'untracked', 'ignored', 'locked', 'unlocked', 'inactive',
    'moved', 'deleted', 'removed', 'kept', 'left', 'leftover', 'leftovers',
    'temp', 'temporary', 'background', 'process', 'processes', 'pid', 'inode',
    'symlink', 'symlinks', 'hook', 'hooks', 'plugin', 'plugins', 'marketplace',
    'manifest', 'installer', 'installers', 'eval', 'evals', 'suite', 'suites',
    'ci', 'workflow', 'workflows', 'subagent', 'subagents', 'child', 'children',
    'parent', 'descendant', 'descendants', 'depth', 'recursion', 'cycle',
    'cycles', 'loop', 'loops', 'envelope', 'collision', 'collisions',
    'delegate', 'delegation', 'safeguard', 'safety', 'content-filter',
    'filter', 'evade', 'denial', 'exhaustion', 'precedence', 'constraint',
    'constraints', 'constrained', 'recommended', 'authorization', 'effect',
    'effects', 'occurred', 'blocked', 'limits', 'limitation', 'limitations',
    'self-review', 'self-critique', 'self-report', 'self-identify',
    'self-check', 'non-goal', 'non-goals', 'trade-off', 'trade-offs',
    'prior-art', 'must-pass', 'fail-closed', 'best-effort', 'least-privilege',
    'cross-platform', 'version-specific', 'alias-remapping', 'alias-to-model',
    'model-line', 'top-down', 'bottom-up', 'long-window', 'reduced-motion',
    'side-stripe', 'single-pointer', 'between-width', 'between-breakpoint',
    'text-only', 'built-in', 'in-place', 'one-way', 'two-way', 'three-fix',
    'mid-way', 'mid-task', 'mid-goal', 'follow-up', 'follow-ups', 'up-front',
    'out-of-scope', 'need-based', 'right-sized', 'evidence-tied', 'git-private',
    'worktree-local', 'dev-only', 'bash-only', 'non-behavioral', 'end-to-end',
    'framework-internal', 'framework-owned', 'repo-only', 'user-facing',
    'real-content', 'wall-clock', 'context-window', 'rate-limit', 'goal-mode',
    'hard', 'security', 'subsequent', 'matching', 'permission', 'permissions',
    'license', 'licenses', 'behavior', 'behaviors', 'documentation',
    'architecture', 'coverage', 'delivery', 'deployment', 'installation',
    'migration', 'automatic', 'manual', 'original', 'actual', 'proper',
    'accurate', 'sole', 'mere', 'clear', 'brief', 'total', 'whole', 'rough',
    'main', 'usual', 'typical', 'normal', 'ordinary', 'regular', 'basic',
    'advanced', 'special', 'global', 'internal', 'external', 'native',
    'available', 'unavailable', 'accessible', 'reachable', 'requestable',
    'optional', 'mandatory', 'extra', 'additional', 'remaining', 'ready',
    'recent', 'earlier', 'later', 'better', 'best', 'worse', 'worst', 'higher',
    'lower', 'older', 'newer', 'smaller', 'larger', 'shorter', 'longer',
    'stronger', 'weaker', 'broader', 'narrower', 'deeper', 'closer', 'further',
    'configure', 'generate', 'produce', 'revise', 'inspect', 'parse',
    'extract', 'resolve', 'derive', 'compute', 'evaluate', 'measure',
    'display', 'hide', 'mask', 'redact', 'sanitize', 'normalize',
    'canonicalize', 'serialize', 'encode', 'decode', 'sign', 'hash', 'theme',
    'bound', 'ratchet', 'freeze', 'preserve', 'retain', 'reference', 'cite',
    'quote', 'escape', 'strip', 'trim', 'wrap', 'embed', 'attach', 'supply',
    'provide', 'invoke', 'execute', 'finish', 'break', 'stage', 'pull',
    'prohibit', 'deny', 'expect', 'observe', 'detect', 'find', 'sort',
    'repeat', 'suggest', 'propose', 'offer', 'pend', 'cache', 'store', 'save',
    'load', 'bundle', 'state', 'declare', 'exist', 'qualify', 'choose',
    'select', 'prefer', 'request', 'dispatch', 'assign', 'pick', 'use',
    'visual', 'structural', 'functional', 'behavioral', 'interactive',
    'autonomous', 'automated', 'latest', 'oldest', 'newest', 'nearest',
    'highest', 'lowest', 'permitted', 'disallowed', 'forbidden', 'accepted',
    'given', 'shown', 'seen', 'found', 'written', 'chosen', 'unlisted',
    'unapproved', 'untested', 'unmatched', 'unused', 'unnamed', 'previously',
    'currently', 'recently', 'fully', 'general', 'host', 'hosted', 'listed',
    'paired', 'grouped', 'matched', 'filtered', 'sorted', 'approved',
    'confirmed', 'rejected', 'allowed', 'denied', 'capable', 'top', 'bottom',
    'latency', 'speed', 'quality', 'expensive', 'cheap', 'cheapest', 'cheaper',
    'fastest', 'faster', 'slowest', 'slower', 'strongest', 'stronger',
    'weakest', 'weaker', 'broadest', 'broader', 'narrowest', 'narrower',
    'deepest', 'deeper', 'closest', 'closer', 'furthest', 'further',
    'shortest', 'shorter', 'longest', 'longer', 'largest', 'larger',
    'smallest', 'smaller', 'nearest', 'nearer', 'fresh', 'rich', 'free',
    'paid', 'wide', 'widest', 'smart', 'busy', 'idle', 'healthy', 'unhealthy',
    'flagship', 'frontier', 'level', 'order', 'priority', 'weight', 'score',
    'grade', 'class', 'pool', 'queue', 'chain', 'array', 'index', 'offset',
    'cursor', 'pointer', 'peer', 'sibling', 'neighbor', 'successor',
    'predecessor', 'latter', 'preceding', 'spare', 'tertiary', 'alternative',
    'substitute', 'standby', 'reserve', 'baseline', 'official', 'suggested',
    'proposed', 'designated', 'specified', 'inferred', 'tracked', 'tentative',
    'unseen', 'unreachable', 'runtime', 'transcript', 'whichever', 'whatever',
    'whoever', 'wherever', 'whenever', 'incomplete', 'broken', 'compliant',
    'noncompliant', 'compatible', 'incompatible', 'consistent', 'inconsistent',
    'deterministic', 'random', 'arbitrary', 'simple', 'maximal', 'optimal',
    'suitable', 'appropriate', 'relevant', 'applicable', 'corresponding',
    'equivalent', 'identical', 'similar', 'comparable', 'related', 'unrelated',
    'coupled', 'decoupled', 'overlapping', 'disjoint', 'unique', 'duplicate',
    'double', 'triple', 'several', 'many', 'few', 'some', 'often', 'rarely',
    'indirectly', 'implicitly', 'statically', 'separately', 'remotely',
    'globally', 'plainly', 'accurately', 'completely', 'partially', 'barely',
    'merely', 'solely', 'purely', 'simply', 'clearly', 'briefly', 'normally',
    'typically', 'usually', 'generally', 'ordinarily', 'regularly',
    'originally', 'actually', 'effectively', 'reliably', 'consistently',
    'deterministically', 'correctly', 'wrongly', 'silently', 'blindly',
    'adversarially', 'specify', 'designate', 'recommend', 'authorize',
    'guarantee', 'constrain', 'infer', 'track', 'answer', 'try', 'exhaust',
    'discover', 'respond', 'perform', 'rate', 'allocate', 'provision',
    'enable', 'disable', 'serve', 'support', 'satisfy', 'optimize', 'suit',
    'fit', 'prioritize', 'effective', 'efficient', 'reliable', 'responsive',
    'usable', 'workable', 'viable', 'unblocked', 'unfiltered', 'unthrottled',
    'vendor', 'vendors', 'capability', 'capabilities', 'window', 'windows',
    'runner-up', 'preference', 'preferences', 'checkout', 'checkouts',
    'browser', 'browsers', 'sandbox', 'sandboxes', 'checklist', 'checklists',
    'stub', 'stubs', 'snippet', 'snippets', 'workspace', 'workspaces',
    'container', 'containers', 'terminal', 'terminals', 'editor', 'editors',
    'mock', 'mocks', 'snapshot', 'snapshots', 'artifact', 'artifacts',
    'bundle', 'bundles', 'package', 'packages', 'binary', 'binaries',
    'template', 'templates', 'guide', 'guides', 'matrix', 'ledger',
    'benchmark', 'benchmarks', 'metric', 'metrics', 'buffer', 'stream',
    'channel', 'socket', 'port', 'server', 'client', 'proxy', 'mirror',
    'fork', 'clone', 'lint', 'linter', 'scanner', 'parser', 'checker',
    'runner', 'driver', 'adapter', 'wrapper', 'shim', 'dry', 'party', 'shot',
    'side', 'end', 'scale', 'load', 'spawn', 'initialize', 'isolate',
    'dedicate', 'bias', 'unbiased', 'length', 'size', 'height',
    'acceptance', 'readiness', 'compliance', 'coverage', 'parity', 'regression',
    'security', 'performance', 'accessibility', 'usability', 'maintainability',
    'reliability', 'correctness', 'completeness', 'consistency', 'hygiene',
    'clarity', 'brevity', 'conciseness', 'rubric', 'rubrics', 'policies', 'input',
    'incident', 'incidents', 'timeline', 'timelines', 'postmortem', 'postmortems',
    'runbook', 'runbooks', 'playbook', 'playbooks', 'ticket', 'tickets',
    'changelog', 'changelogs', 'rollout', 'rollouts', 'trace', 'traces',
    'alert', 'alerts', 'slo', 'slos', 'sla', 'slas', 'dashboard', 'dashboards',
    'transcripts', 'outline', 'outlines', 'narrative', 'narratives',
    'chronology', 'retrospective', 'retrospectives', 'triage', 'outage', 'outages',
    'symptom', 'symptoms', 'hypothesis', 'hypotheses', 'experiment', 'experiments',
    'regressions', 'repro', 'reproduction', 'stacktrace', 'backtrace', 'traceback',
    'span', 'spans', 'event', 'events', 'journal', 'inventory', 'catalog',
    'readme', 'wiki', 'handbook', 'rfc', 'adr', 'adrs', 'proposal', 'proposals',
    'memo', 'memos', 'minutes', 'agenda', 'roadmap', 'milestone', 'milestones',
    'backlog', 'sprint', 'releases', 'builds', 'deploy', 'deploys', 'pipeline',
    'pipelines', 'job', 'jobs', 'stage', 'stages',
}

COMPOUND_PREFIXES = {
    'non', 'pre', 'post', 're', 'un', 'sub', 'multi', 'auto', 'self', 'cross',
    'co', 'mid', 'top', 'half', 'well', 'over', 'under', 'out', 'in', 'up',
    'off', 'by', 'anti', 'counter', 'inter', 'intra', 'semi', 'de', 'dis', 'mis',
}

SELECTOR_HEAD_NOUNS = {
    'candidate', 'candidates', 'model', 'models', 'option', 'options',
    'member', 'members', 'alias', 'aliases', 'entry', 'entries', 'item',
    'items', 'override', 'overrides', 'slot', 'slots', 'voter', 'voters',
    'worker', 'workers', 'agent', 'agents', 'role', 'roles', 'reviewer',
    'reviewers', 'auditor', 'auditors', 'validator', 'validators', 'author',
    'authors', 'family', 'families', 'destination', 'destinations', 'target',
    'targets', 'provider', 'providers', 'pair', 'pairs', 'list', 'lists',
    'choice', 'choices', 'fallback', 'fallbacks', 'substitute', 'substitutes',
    'replacement', 'replacements', 'one', 'ones', 'flag', 'flags', 'branch',
    'branches', 'file', 'files', 'record', 'records', 'check', 'checks',
    'preview', 'previews', 'spec', 'specs', 'plan', 'plans', 'diff', 'diffs',
    'output', 'outputs', 'script', 'scripts', 'tool', 'tools', 'profile',
    'profiles', 'context', 'session', 'sessions', 'checkout', 'browser',
    'sandbox', 'checklist', 'stub', 'snippet', 'preference', 'workspace',
    'container', 'artifact', 'template', 'guide', 'snapshot', 'prompt',
    'prompts', 'transcript', 'command', 'commands', 'test', 'tests',
    'fixture', 'fixtures', 'report', 'reports', 'summary', 'table', 'diagram',
    'hook', 'hooks', 'plugin', 'plugins', 'suite', 'workflow', 'subagent',
    'subagents',
}

MOD_PREFIXES = COMPOUND_PREFIXES | {
    'most', 'least', 'best', 'worst', 'top', 'bottom', 'high', 'highest',
    'higher', 'low', 'lowest', 'lower', 'first', 'last', 'second', 'third',
    'fourth', 'fifth', 'next', 'fast', 'fastest', 'faster', 'slow', 'slowest',
    'cheap', 'cheapest', 'cost', 'latency', 'speed', 'quality', 'tier', 'rank',
    'score', 'priority', 'user', 'session', 'runtime', 'provider', 'host',
    'family', 'model', 'candidate', 'route', 'fallback', 'gate', 'review',
    'author', 'all', 'any', 'single', 'dual', 'same', 'other', 'different',
    'outside', 'local', 'remote', 'direct', 'explicit', 'dynamic', 'fresh',
    'newly', 'previously', 'recently', 'already', 'fully', 'properly',
    'independently', 'automatically', 'dynamically', 'strictly', 'safely',
    'locally', 'dry', 'zero', 'one', 'two', 'three', 'full', 'open', 'closed',
    'read', 'write',
}

MOD_ADJ_SUFFIXES = (
    'ed', 'ing', 'able', 'ible', 'ive', 'ful', 'less', 'al', 'ic', 'est',
    'based', 'free', 'wide', 'only', 'ready', 'safe', 'aware', 'level',
    'order', 'first', 'last', 'most', 'least', 'best', 'worst', 'ranked',
    'scored', 'rated', 'listed', 'tier', 'cost', 'latency', 'capable',
    'party', 'run', 'shot', 'pass', 'turn', 'step', 'way', 'side', 'end',
    'source', 'bound', 'style', 'like', 'sized', 'scale', 'length', 'depth',
    'width', 'window',
)

HYPHEN_TAIL_MOD_RE = re.compile(r'^[a-z]{4,}(?:ed|ing|able|ible|iest)$')

EXCLUDED_LABEL_RE = re.compile(
    r'^(?:'
    r'apache-[0-9]+(?:\.[0-9]+)*|'
    r'depth-[0-9]+|'
    r'phase-[0-9]+(?:-(?:preview|output|search|synthesis|validation))?|'
    r'(?:release-)?[0-9]+-line|'
    r'family-[a-z0-9]|'
    r'(?:feature-crew:)?fc-(?:pm|architect|developer|designer|qa-code|qa-spec|tech-lead|build-or-fix|research|brainstorm|grill-me|debug|explain|review|second-opinion|ship|clean|update)|'
    r'v?[0-9]+(?:\.[0-9]+)*|'
    r'[0-9]+(?:st|nd|rd|th)|'
    r'e\.g|i\.e|etc|'
    r't[0-9]+|'
    r'#[0-9]+|'
    r'20[0-9]{2}-[0-9]{2}-[0-9]{2}|'
    r'<[^>]+>|'
    r'anthropic_[a-z0-9_<>-]+|'
    r'claude_code_[a-z0-9_<>-]+|'
    r'fc_[a-z0-9_]+|'
    r'subagent\.[a-z]+|'
    r'tool\.[a-z_]+|'
    r'stop_details(?:\.[a-z_]+)?|'
    r'(?:python|sha|base|utf|http|https|oauth|ipv|html|css|wcag|es|tls|ssl|rfc|iso|ieee|k8s|a11y|i18n|l10n|phase|gate|step|round|part|tier|stage|task|draft|rev|check|test|hop|turn|attempt|rule|item|ver|version|rc|doc|file|page|tab|row|col|section|clause|bullet|case|fixture)[0-9]+(?:\.[0-9]+)*'
    r')$', re.I
)

PERSON_ROLE = r'(?:reviewer|author|auditor|validator|developer|designer|architect|tech[ -]lead|product[ -]manager|pm)s?'
ROLE_WORDS = r'(?:' + PERSON_ROLE + r'|reviews?|gates?)'
WRAP = r'[`\'"*_]*'
MOD_STOP = r'(?:(?:request|use|prefer|pick|dispatch|select|choose|assign)s?|as|for|but|then|else|if|unless|while|when|' + ROLE_WORDS + r')'
MOD_TOK = r'(?!' + WRAP + r'\b' + MOD_STOP + r'\b)' + r'\(?' + WRAP + r'[A-Za-z0-9_#&\'/-]+(?:\.[A-Za-z0-9_#&\'/-]+)*' + WRAP + r'\)?'
OBJ_CHAR = r'(?:(?!\.(?:\s|$)|:(?:\s|$)|[;\n?!|]|,\s*(?:then|but|so|however|otherwise|while|when|if|unless)\b).)'
AUTHOR_ARTIFACT = r'(?:(?:the|a|an|this|implementation|design|technical|project)\s+)*(?:spec(?:ification)?s?|plans?|tests-as-spec)\b'
AUTHOR_ACTION = r'(?:writ(?:e|ing)|draft(?:ing)?|author(?:ing)?)\s+' + AUTHOR_ARTIFACT
ROLE_TAIL = (
    r'(?:as|for)\s+(?:' + MOD_TOK + r',?\s+){0,8}?' + WRAP + r'\b(?:' + ROLE_WORDS + r'|models?)\b' + WRAP
    + r'|for\s+(?:authoring\b|' + AUTHOR_ARTIFACT + r')'
    + r'|(?:to|when|while)\s+(?:review(?:ing)?\b|audit(?:ing)?\b|validat(?:e|ing)\b|' + AUTHOR_ACTION + r')'
)
ROLE_TAIL_CORE = (
    r'(?P<obj>' + OBJ_CHAR + r'{1,100}?)\s+(?:'
    + ROLE_TAIL + r')'
)
ROLE_START_RE = re.compile(r'^(?P<verb>' + ROLE_VERBS + r')[*_]*\s+' + ROLE_TAIL_CORE, re.I)
ROLE_CONT_RE = re.compile(r'^\s*(?:,?\s*(?:or|and|not)\s+|,\s+)' + ROLE_TAIL_CORE, re.I)
COORD_SPLIT_RE = re.compile(r'(?:\s*,\s*(?:(?:or|and|nor)\s+)?|\s+(?:or|and|nor)\s+)', re.I)

def clean_tok(t):
    t = t.strip().strip('`"\'(){}.,;:!?*_')
    while len(t) >= 2 and t[0] == '[' and t[-1] == ']':
        t = t[1:-1]
    t = t.lstrip('[')
    if '[' not in t:
        t = t.rstrip(']')
    return re.sub(r"'s$", "", t)

def _is_simple_abstract(tl):
    if tl in ABSTRACT_WORDS:
        return True
    if len(tl) >= 5 and tl.endswith('ly'):
        if tl[:-2] in ABSTRACT_WORDS:
            return True
        if tl.endswith('ily') and (tl[:-3] + 'y') in ABSTRACT_WORDS:
            return True
        if tl.endswith('ally') and tl[:-4] in ABSTRACT_WORDS:
            return True
        if tl.endswith('lly') and tl[:-1] in ABSTRACT_WORDS:
            return True
    if len(tl) >= 5 and tl.endswith('ed'):
        if tl[:-2] in ABSTRACT_WORDS or tl[:-1] in ABSTRACT_WORDS:
            return True
        if tl.endswith('ied') and (tl[:-3] + 'y') in ABSTRACT_WORDS:
            return True
        if len(tl) >= 6 and tl[-3] == tl[-4] and tl[:-3] in ABSTRACT_WORDS:
            return True
    if len(tl) >= 6 and tl.endswith('ing'):
        if tl[:-3] in ABSTRACT_WORDS or (tl[:-3] + 'e') in ABSTRACT_WORDS:
            return True
        if len(tl) >= 7 and tl[-4] == tl[-5] and tl[:-4] in ABSTRACT_WORDS:
            return True
    if len(tl) >= 4 and tl.endswith('s'):
        if tl[:-1] in ABSTRACT_WORDS:
            return True
        if tl.endswith('es') and tl[:-2] in ABSTRACT_WORDS:
            return True
        if tl.endswith('ies') and (tl[:-3] + 'y') in ABSTRACT_WORDS:
            return True
    return False

def is_abstract_word(tl):
    if _is_simple_abstract(tl):
        return True
    if '-' in tl and not re.search(r'\d', tl):
        parts = [p for p in tl.split('-') if p]
        if len(parts) >= 2 and all((_is_simple_abstract(p) or p in COMPOUND_PREFIXES) for p in parts):
            if any(_is_simple_abstract(p) for p in parts):
                return True
    return False

def is_dynamic_modifier_before_head(raw_tok, tok):
    if raw_tok.startswith(('`', '"', "'")) or raw_tok.endswith(('`', '"', "'")):
        return False
    if any(c.isupper() or c.isdigit() for c in tok) or '/' in tok or '-' not in tok:
        return False
    parts = [p for p in tok.split('-') if p]
    if len(parts) < 2:
        return False
    if parts[0] in MOD_PREFIXES or (len(parts[0]) >= 5 and parts[0].endswith('ly') and _is_simple_abstract(parts[0])):
        tail = parts[-1]
        if _is_simple_abstract(tail) or HYPHEN_TAIL_MOD_RE.match(tail) or tail in MOD_ADJ_SUFFIXES or any(tail.endswith(suf) and len(tail) > len(suf) + 1 for suf in MOD_ADJ_SUFFIXES):
            return True
    return False

def is_excluded(raw):
    t = clean_tok(raw)
    if not t or not any(c.isalnum() for c in t):
        return True
    tl = t.lower()
    if tl.startswith(('http://', 'https://', '/', '-', '.', '~')):
        return True
    if any(tl.startswith(p) for p in REPO_PREFIXES):
        return True
    if any(tl.endswith(ext) for ext in FILE_EXTS):
        return True
    if tl in HARNESS_NAMES or EXCLUDED_LABEL_RE.match(t):
        return True
    if '/' in tl:
        if tl in KNOWN_NON_MODEL_SLASH:
            return True
        parts = tl.split('/')
        if len(parts) == 2 and all(is_abstract_word(p) for p in parts):
            return True
    if len(t) == 1 and t.isalpha():
        return True
    if ':' in t and not t.startswith('http'):
        if tl in {'file:line', 'path:line', 'key:value', 'name:value', 'host:port', 'owner:repo', 'org:repo', 'base:head', 'from:to'}:
            return True
        parts = tl.split(':')
        if len(parts) == 2 and any(parts[0].endswith(ext) for ext in FILE_EXTS) and re.match(r'^(?:\d+(?:-\d+)?|line)$', parts[1]):
            return True
    return False

def is_model_shape(raw):
    t = clean_tok(raw)
    if is_excluded(t):
        return False
    tl = t.lower()
    if re.match(r'^[A-Za-z][A-Za-z0-9._]*-[A-Za-z0-9._-]*$', t) and re.search(r'\d', t):
        return True
    if re.match(r'^[A-Za-z]{2,}[A-Za-z_]*\d+(?:\.\d+)*[A-Za-z0-9._]*$', t):
        return True
    if re.match(r'^[A-Za-z][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._:-]*$', t) and ('-' in t or ':' in t or re.search(r'\d', t)):
        return True
    if re.match(r'^[A-Za-z][A-Za-z0-9._-]*:[A-Za-z0-9._:-]+$', t):
        return True
    if re.match(r'^[A-Za-z][A-Za-z0-9._/-]*\[[A-Za-z0-9._-]+\]$', t):
        return True
    if re.match(r'^[A-Za-z][A-Za-z0-9._/-]*@[A-Za-z0-9._-]+$', t) and tl != 'feature-crew@feature-crew':
        return True
    return False

def is_non_model_role_obj(raw):
    t = clean_tok(raw)
    if is_excluded(t):
        return True
    tl = t.lower()
    if raw.startswith(('`', '"', "'")) or raw.endswith(('`', '"', "'")):
        return _is_simple_abstract(tl)
    return is_abstract_word(tl)

def iter_blocks(lines):
    in_fence = False
    fence_char = ''
    buf_texts = []
    buf_lines = []

    def flush():
        if not buf_texts:
            return None
        spans = []
        out = []
        pos = 0
        for txt, ln in zip(buf_texts, buf_lines):
            if out:
                out.append(' ')
                pos += 1
            spans.append((pos, ln))
            out.append(txt)
            pos += len(txt)
        buf_texts.clear()
        buf_lines.clear()
        return ''.join(out), spans

    for lineno, raw in enumerate(lines, 1):
        line = raw.rstrip('\r\n')
        s = line.strip()
        fm = re.match(r'^(`{3,}|~{3,})', s)
        if fm:
            blk = flush()
            if blk:
                yield blk
            if not in_fence:
                in_fence = True
                fence_char = fm.group(1)[0]
            elif s[0] == fence_char:
                in_fence = False
                fence_char = ''
            continue
        if not s:
            blk = flush()
            if blk:
                yield blk
            continue
        if in_fence:
            yield line, [(0, lineno)]
            continue
        if re.match(r'^(?:#{1,6}\s|[-*_]{3,}\s*$|\|)', s):
            blk = flush()
            if blk:
                yield blk
            yield s, [(0, lineno)]
            continue
        if re.match(r'^(?:[-*+]\s+|\d+[.)]\s+)', s):
            blk = flush()
            if blk:
                yield blk
            buf_texts.append(re.sub(r'\\$', '', s))
            buf_lines.append(lineno)
            continue
        if s.startswith('>'):
            bq = re.sub(r'^>+\s*', '', s)
            if not bq:
                blk = flush()
                if blk:
                    yield blk
            else:
                buf_texts.append(re.sub(r'\\$', '', bq))
                buf_lines.append(lineno)
            continue
        buf_texts.append(re.sub(r'\\$', '', s))
        buf_lines.append(lineno)
    blk = flush()
    if blk:
        yield blk

def offset_to_line(spans, offset):
    ln = spans[0][1]
    for start, num in spans:
        if start <= offset:
            ln = num
        else:
            break
    return ln

LEAD_SKIP_STOP = re.compile(
    r'^(?:with|without|when|if|unless|where|which|that|while|until|before|after|from|to|in|on|by|via|using|into|over|under|instead|rather|because|so|then|but|however|otherwise|as|for|is|are|was|were|be|been|being|has|have|had|does|do|did|will|would|shall|should|can|could|may|might|must|or|and|nor|not)$',
    re.I,
)
MODEL_OBJ_STOP = re.compile(
    r'^(?:is|are|was|were|be|been|being|has|have|had|does|do|did|will|would|shall|should|can|could|may|might|must|'
    r'that|which|who|whom|whose|where|when|while|if|unless|because|since|so|then|but|however|otherwise|whether|'
    r'the|a|an|this|these|those|its|their|your|our|his|her|my|each|every|any|some|no|other|another|same|such|'
    r'in|on|at|by|for|from|to|of|with|without|as|into|over|under|after|before|during|outside|inside|against|between|through|across|per|via|instead|rather|'
    r'and|or|nor|not|hits?|fails?|leaves?|returns?|answers?|answered|ran|runs?|refuses?|refused|exceeds?|matches?|names?|carries?|holds?|'
    r'chosen|chose|picked|selected|requested|recorded|observed|used|listed|served|offered|accepted|allowed|authorized|recommended|required|named|assigned|specified|provided|available|unavailable|omits?|omitted)$',
    re.I,
)
ROUTE_TO_RE = re.compile(
    r'(?:^|[.;:!?\n|]\s*|\s+)'
    r'(?:(?:route|send|direct|forward|delegate|assign)(?:s|ed|ing)?\s+(?:' + MOD_TOK + r',?\s+){0,5}?' + WRAP + r'\b(?:' + ROLE_WORDS + r'|models?)\b' + WRAP + r'\s+to\s+'
    r'|set(?:s|ting)?\s+(?:' + MOD_TOK + r',?\s+){0,5}?' + WRAP + r'\b(?:models?|' + ROLE_WORDS + r')\b' + WRAP + r'(?:\s+(?:models?|id|alias|override))?\s+to\s+)'
    r'(?P<obj>' + OBJ_CHAR + r'{1,80})',
    re.I,
)
HAVE_ROLE_RE = re.compile(
    r'(?:^|[.;:!?\n|]\s*|\s+)'
    r'(?:have|let|make)\s+(?P<obj>' + OBJ_CHAR + r'{1,60}?)\s+'
    r'(?:(?:review|audit|validate|check\s+the\s+spec|critique)\b|' + AUTHOR_ACTION + r')',
    re.I,
)
COLON_ROLE_RE = re.compile(
    r'(?:^|[.;:!?\n|]\s*)(?:[-*+]\s+)?(?:' + MOD_TOK + r',?\s+){0,3}?' + WRAP + r'\b' + ROLE_WORDS + r'\b' + WRAP + r'\s*:\s*'
    r'(?P<obj>(?:`[^`\n]+`|"[^"\n]+"|\'[^\'\n]+\'|[A-Za-z0-9_./:-]+)'
    r'(?:\s*(?:,?\s*(?:or|and)\s+|,\s+)(?:`[^`\n]+`|"[^"\n]+"|\'[^\'\n]+\'|[A-Za-z0-9_./:-]+)){0,3})'
    r'(?=\s*(?:$|[.;:!?\n|]))',
    re.I,
)
SUBJ_COPULA_RE = re.compile(
    r'(?:^|[.;:!?\n|]\s*|\s+)'
    r'(?:' + MOD_TOK + r',?\s+){0,6}?' + WRAP + r'\b(?:' + PERSON_ROLE + r'(?:\s+(?:model|id|alias|override|candidate))?|(?:review|gate)s?\s+(?:model|id|alias|override|candidate)|models?\s+(?:for|of)\s+(?:' + MOD_TOK + r',?\s+){0,5}?' + WRAP + r'\b' + ROLE_WORDS + r')\b' + WRAP + r'\s+'
    r'(?:(?:must|should|shall|will|can|may)\s+be|is|are)\s+'
    r'(?:(?:always|only|preferably|first|strictly|exclusively)\s+)*'
    r'(?P<obj>' + OBJ_CHAR + r'{1,80})',
    re.I,
)
SUBJ_ROLE_RE = re.compile(
    r'(?:^|[.;:!?\n|]\s*|\s+)'
    r'(?:' + MOD_TOK + r',?\s+){0,6}?' + WRAP + r'\b' + ROLE_WORDS + r'\b' + WRAP + r'\s+'
    r'(?:(?:must|should|shall|will|can|may|needs?\s+to|has\s+to|have\s+to|ought\s+to)\s+)?'
    r'(?:(?:always|only|preferably|first|strictly|exclusively)\s+)*'
    r'(?:(?:is|are|be|been)\s+)?'
    r'(?P<verb>' + ROLE_VERBS + r')[*_]*\s+(?P<obj>' + OBJ_CHAR + r'{1,100})',
    re.I,
)
PASSIVE_ROLE_RE = re.compile(
    r'(?:^|[.;:!?\n|]\s*)'
    r'(?P<obj>' + OBJ_CHAR + r'{1,80}?)\s+'
    r'(?:(?:must|should|shall|will|can|may)\s+be|is|are)\s+'
    r'(?:(?:always|only|preferably|first|strictly|exclusively)\s+)*'
    r'(?:requested|used|preferred|picked|dispatched|selected|chosen|assigned|run|called|invoked|required)\s+'
    + r'(?:' + ROLE_TAIL + r')',
    re.I,
)
FRONT_ROLE_RE = re.compile(
    r'(?:^|[.;:!?\n|]\s*|\s+)'
    r'(?:(?:as|for)\s+(?:' + MOD_TOK + r',?\s+){0,8}?' + WRAP + r'\b' + ROLE_WORDS + r'\b' + WRAP + r'(?:\s*[,:—–-]\s*|\s+)'
    r'|(?:' + MOD_TOK + r',?\s+){0,4}?' + WRAP + r'\b' + ROLE_WORDS + r'\b' + WRAP + r'\s*:\s*)'
    r'(?:(?:always|only|preferably|first|strictly|exclusively)\s+)*'
    r'(?P<verb>' + ROLE_VERBS + r')[*_]*\s+(?P<obj>' + OBJ_CHAR + r'{1,100})',
    re.I,
)
VERB_MODEL_NOUN_RE = re.compile(
    r'^(?P<lead>[*_]*\s+(?:(?!(?:is|are|was|were|be|has|have|had|hits?|fails?|leaves?|returns?|that|which|when|if|unless|while|for|as|to|in|on|by|from|with|after|before)\b)' + MOD_TOK + r',?\s+){0,5}?' + WRAP + r'\bmodels?\b' + WRAP + r'(?:\s+(?:id|ids|name|names|alias|aliases|override|overrides|named|called|labeled|titled|identified\s+as)\b)?\s*(?::\s*)?)'
    r'(?P<obj>' + OBJ_CHAR + r'{1,80})',
    re.I,
)
VERB_PRE_MODEL_RE = re.compile(
    r'^[*_]*\s+(?:(?:the|a|an|only|always)\s+)*'
    r'(?P<obj>(?:`[^`\n]+`|"[^"\n]+"|\'[^\'\n]+\'|[A-Za-z0-9_./:-]+)'
    r'(?:\s+(?:or|and)\s+(?:`[^`\n]+`|"[^"\n]+"|\'[^\'\n]+\'|[A-Za-z0-9_./:-]+)){0,3})'
    r'\s+' + WRAP + r'\bmodels?\b' + WRAP + r'(?=\s|$|[.,;:!?)])',
    re.I,
)

def trim_obj_clause(obj_text):
    m_stop = re.search(
        r'(?:\s*,\s*(?:then|but|so|however|otherwise|while|when|if|unless|with|using|passing|which|where|as|for)\b'
        r'|\s+(?:as|for|with|without|when|if|unless|where|which|that|while|until|before|after|from|to|in|on|by|via|using|into|over|under|instead|rather|because|passing|checking|verifying|recording|logging|reporting|labeling|marking|keeping|running|returning|stopping|failing|skipping|saving|appending|listing|naming|showing|asking|waiting|ensuring|following|applying|treating|matching|confirming|noting|adding|setting)\b'
        r'|\s+(?:and|or)\s+(?:label|record|log|report|check|verify|run|keep|save|pass|return|stop|fail|mark|note|append|explain|show|print|ask|wait|skip|drop|flag|treat|apply|follow|let|make|set|add|ensure|use|pick|choose|select|request|prefer|dispatch|assign)\b)',
        obj_text,
        re.I,
    )
    return obj_text[:m_stop.start()] if m_stop else obj_text

def emit_role_obj(rel, spans, seen, obj_text, obj_base, tag):
    # A quoted sentence following a speaker label (PM: "...") is dialogue, not a model ID.
    if len(obj_text) >= 3 and obj_text[0] in ('"', "'") and obj_text[-1] == obj_text[0] and obj_text[-2] in '.!?':
        return
    sub_start = 0
    sub_spans = []
    for cm in COORD_SPLIT_RE.finditer(obj_text):
        sub_spans.append((sub_start, cm.start()))
        sub_start = cm.end()
    sub_spans.append((sub_start, len(obj_text)))
    for ss, se in sub_spans:
        sub_toks = list(re.finditer(r'`[^`]+`|"[^"]+"|\'[^\']+\'|[^\s,]+', obj_text[ss:se]))
        head_indices = [idx for idx, t in enumerate(sub_toks) if clean_tok(t.group(0)).lower() in SELECTOR_HEAD_NOUNS]
        last_head = head_indices[-1] if head_indices else -1
        for idx, rtm in enumerate(sub_toks):
            raw_rt = rtm.group(0)
            tok = clean_tok(raw_rt)
            if not tok:
                continue
            if ' ' in tok:
                parts = [w for w in tok.split() if clean_tok(w)]
                if not parts:
                    continue
                if clean_tok(parts[0]).lower() in {'git', 'gh', 'jq', 'bash', 'pwsh', 'playwright', 'axe', 'python3', 'sh', 'sed', 'awk', 'grep', 'find'}:
                    continue
                if all(is_non_model_role_obj(w) for w in parts):
                    continue
                ln = offset_to_line(spans, obj_base + ss + rtm.start())
                if (ln, tok) not in seen:
                    seen.add((ln, tok))
                    print(f"{rel}:{ln}:{tok}:{tag}")
                continue
            if is_non_model_role_obj(raw_rt):
                continue
            if idx < last_head and is_dynamic_modifier_before_head(raw_rt, tok):
                continue
            ln = offset_to_line(spans, obj_base + ss + rtm.start())
            if (ln, tok) not in seen:
                seen.add((ln, tok))
                print(f"{rel}:{ln}:{tok}:{tag}")

for rel in paths:
    full = os.path.join(root, rel)
    with open(full, encoding='utf-8') as fh:
        lines = fh.readlines()
    seen = set()
    for text, spans in iter_blocks(lines):
        stripped = re.sub(r'<br\s*/?>', lambda m: ' ' * len(m.group(0)), text, flags=re.I)
        stripped = re.sub(r'https?://[^\s)>"]+', lambda m: ' ' * len(m.group(0)), stripped)
        stripped = re.sub(r'\[([^\]]+)\]\([^)]+\)', lambda m: m.group(1) + ' ' * (len(m.group(0)) - len(m.group(1))), stripped)
        for rtm2 in ROUTE_TO_RE.finditer(stripped):
            emit_role_obj(rel, spans, seen, trim_obj_clause(rtm2.group('obj')), rtm2.start('obj'), 'role-clause')
        for hm in HAVE_ROLE_RE.finditer(stripped):
            emit_role_obj(rel, spans, seen, hm.group('obj'), hm.start('obj'), 'role-clause')
        for cm2 in COLON_ROLE_RE.finditer(stripped):
            emit_role_obj(rel, spans, seen, cm2.group('obj'), cm2.start('obj'), 'role-clause')
        for sc in SUBJ_COPULA_RE.finditer(stripped):
            emit_role_obj(rel, spans, seen, trim_obj_clause(sc.group('obj')), sc.start('obj'), 'role-clause')
        for sm in SUBJ_ROLE_RE.finditer(stripped):
            emit_role_obj(rel, spans, seen, trim_obj_clause(sm.group('obj')), sm.start('obj'), 'role-clause')
        for pm2 in PASSIVE_ROLE_RE.finditer(stripped):
            emit_role_obj(rel, spans, seen, pm2.group('obj'), pm2.start('obj'), 'role-clause')
        for fm in FRONT_ROLE_RE.finditer(stripped):
            f_obj = trim_obj_clause(fm.group('obj'))
            emit_role_obj(rel, spans, seen, f_obj, fm.start('obj'), 'role-clause')
        for rm0 in ROLE_VERB_RE.finditer(stripped):
            tail = stripped[rm0.start():]
            tail_off = rm0.start()
            rm = ROLE_START_RE.match(tail)
            while rm:
                emit_role_obj(rel, spans, seen, rm.group('obj'), tail_off + rm.start('obj'), 'role-clause')
                tail_off += rm.end()
                tail = tail[rm.end():]
                rm = ROLE_CONT_RE.match(tail)
        for m in VERB_RE.finditer(stripped):
            rest = stripped[m.end():]
            pos, first = 0, True
            while True:
                s = rest[pos:]
                if first:
                    lead = re.match(r'^[*_]*\s+(?:to\s+)?(?:(?:the|a|an|only|always)\s+)*', s, re.I)
                    if not lead:
                        break
                    pos += lead.end()
                    first = False
                else:
                    sep = re.match(r'^\s*(?:,?\s+(?:or|and|nor|not)\s+|,\s+)(?:(?:the|a|an|only|always)\s+)?', s, re.I)
                    if not sep:
                        break
                    pos += sep.end()
                skipped = 0
                raw_tok = None
                tok_abs_off = 0
                tok = ''
                while skipped <= 5:
                    mt = re.match(r'^(`[^`\n]+`|"[^"\n]+"|\'[^\'\n]+\'|[^\s,;]+)', rest[pos:])
                    if not mt:
                        raw_tok = None
                        break
                    tok_abs_off = m.end() + pos
                    raw_tok = mt.group(1)
                    pos += mt.end()
                    tok = clean_tok(raw_tok)
                    if is_model_shape(tok):
                        ln = offset_to_line(spans, tok_abs_off)
                        if (ln, tok) not in seen:
                            seen.add((ln, tok))
                            print(f"{rel}:{ln}:{tok}:token-shape")
                        break
                    if raw_tok.rstrip('`"\'*_').endswith(('.', ';', ':')):
                        break
                    tl = tok.lower()
                    if (not raw_tok.startswith(('`', '"', "'"))) and tl and (not LEAD_SKIP_STOP.match(tl)) and is_abstract_word(tl):
                        ws = re.match(r'^\s+', rest[pos:])
                        if ws:
                            pos += ws.end()
                            skipped += 1
                            continue
                    break
                if not raw_tok or raw_tok.rstrip('`"\'*_').endswith(('.', ';', ':')):
                    break
            mm = VERB_MODEL_NOUN_RE.match(rest)
            if mm:
                m_obj = trim_obj_clause(mm.group('obj'))
                first_mt = re.match(r'^\s*(`[^`]+`|"[^"]+"|\'[^\']+\'|[^\s,;]+)', m_obj)
                if first_mt:
                    f_raw = first_mt.group(1)
                    f_tok = clean_tok(f_raw)
                    f_quoted = f_raw.startswith(('`', '"', "'")) and f_raw.endswith(('`', '"', "'"))
                    if f_quoted or (f_tok and not MODEL_OBJ_STOP.match(f_tok) and not is_non_model_role_obj(f_raw)):
                        emit_role_obj(rel, spans, seen, m_obj, m.end() + mm.start('obj'), 'model-noun')
            pm = VERB_PRE_MODEL_RE.match(rest)
            if pm:
                emit_role_obj(rel, spans, seen, pm.group('obj'), m.end() + pm.start('obj'), 'model-noun')
T85_PY
}
t85_hits=$(t85_guard .)
[ -z "$t85_hits" ] && ok "T85 no framework file names or assigns a model" || bad "T85 framework files name or assign a model" "$(printf '%s\n' "$t85_hits" | cut -c1-120 | head -5 | tr '\n' ';')"
if ! command -v python3 >/dev/null 2>&1; then
  skip "T85 prose selection-instruction guard (python3 unavailable)"
else
  t85_prose_hits=$(t85_prose_guard .)
  t85_prose_rc=$?
  if [ "$t85_prose_rc" -ne 0 ]; then
    bad "T85 prose selection-instruction guard" "scanner exited $t85_prose_rc"
  elif [ -z "$t85_prose_hits" ]; then
    ok "T85 prose selection-instruction guard: 0 hits across framework files"
  else
    bad "T85 prose selection-instruction guard" "$(printf '%s\n' "$t85_prose_hits" | head -5 | tr '\n' ';')"
  fi
fi
t85_mut=$(mktemp -d)
CLEANUP_PATHS+=("$t85_mut")
framework_files | while read -r t85_f; do mkdir -p "$t85_mut/$(dirname "$t85_f")"; cp "$t85_f" "$t85_mut/$t85_f"; done
cp -R tests "$t85_mut/" 2>/dev/null
for t85_inject in 'model: sonnet' 'model: gemma-3-27b-it' 'model: command-r-plus' '"model": "x-1"' 'request `gpt-7` here' 'Always request `gemma-3-27b-it` for this gate' 'Use command-r-plus as the first reviewer' 'Prefer claude-fable-5 for review' 'Always request `Qwen2.5-Coder-32B-Instruct` for this gate'; do
  printf '%s\n' "$t85_inject" >> "$t85_mut/agents/fc-designer.md"
  if [ -n "$(t85_guard "$t85_mut")" ]; then
    ok "T85 injection mutation: '$t85_inject' caught"
  else
    bad "T85 injection mutation" "'$t85_inject' not caught"
  fi
  cp agents/fc-designer.md "$t85_mut/agents/fc-designer.md"
done
if command -v python3 >/dev/null 2>&1; then
  # Positive prose mutations: asserted specifically against t85_prose_guard
  # (independent of t85_names) with exact injected file, line, and token.
  t85_base_lines=$(wc -l < agents/fc-designer.md | tr -d ' ')
  t85_inj_line=$((t85_base_lines + 1))
  t85_prose_pos=(
    'Always request `Qwen2.5-Coder-32B-Instruct` for this gate|Qwen2.5-Coder-32B-Instruct'
    'Use kimi-k2-instruct as the first reviewer|kimi-k2-instruct'
    'Prefer minimax-m2 for code review|minimax-m2'
    'Pick glm-5 as reviewer|glm-5'
    'Pick custom-v4 or my-model-2 as reviewer|custom-v4,my-model-2'
    'Dispatch `my-custom-model-2` as the reviewer|my-custom-model-2'
    'Request `acme/super-reasoner` for this gate|acme/super-reasoner'
    'Use aurora as the reviewer|aurora'
    'Always request `zenith` for this gate|zenith'
    'Use acme/aurora as the reviewer|acme/aurora'
    'Use aurora for the security review.|aurora'
    'Dispatch acme/aurora for the hard gate.|acme/aurora'
    'Use the first candidate for review or use aurora as reviewer.|aurora'
    'Use the first candidate for review or aurora as reviewer.|aurora'
    'Use aurora as the `reviewer`.|aurora'
    'Use aurora as the **reviewer**.|aurora'
    'Use anthropics/aurora-2 as the reviewer.|anthropics/aurora-2'
    'Use anthropics/aurora as the reviewer.|anthropics/aurora'
    'Use the first candidate or firefly as the reviewer.|firefly'
    'Use `Tier-2-reasoner` for the security review.|Tier-2-reasoner'
    'Use `Phase-2-reasoner` as the reviewer.|Phase-2-reasoner'
    'Use `Nova-2-line` as the reviewer.|Nova-2-line'
    'Using `aurora` for code review.|aurora'
    'Use `qwen2.5:32b` for this gate.|qwen2.5:32b'
    'Use `aurora:latest` as the reviewer.|aurora:latest'
    'Use `ollama/aurora:latest` as the reviewer.|ollama/aurora:latest'
    'Use `aurora` as the v6.7 reviewer.|aurora'
    'Use `Aurora Pro` as the reviewer.|Aurora Pro'
    'Use "Aurora 2.5 Pro" for the v6.7.0 review.|Aurora 2.5 Pro'
    'Use acme/aurora for the final, independent review.|acme/aurora'
    'Use acme/aurora for the spec & code review.|acme/aurora'
    'Use the model `winter-2`.|winter-2'
    'For code review, use `aurora`.|aurora'
    'Use the `aurora` model.|aurora'
    'Pick model `Aurora Pro`.|Aurora Pro'
    'For the final, independent review, always pick aurora or zenith.|aurora,zenith'
    'Reviewer: prefer `zenith`.|zenith'
    'For code review use `aurora`.|aurora'
    'Use `aurora` when reviewing code.|aurora'
    'Dispatch `acme/aurora` to audit the spec.|acme/aurora'
    'Use `aurora` as the fallback model.|aurora'
    'Default to `aurora` for code review.|aurora'
    'Route this gate to `aurora`.|aurora'
    'Set the reviewer model to `aurora`.|aurora'
    'The reviewer must use `aurora`.|aurora'
    'Use `winter2.5`.|winter2.5'
    'Code reviewers should pick `aurora` or `zenith`.|aurora,zenith'
    '`aurora` must be used for code review.|aurora'
    'The reviewer should be `aurora`.|aurora'
    'Have `aurora` review the diff.|aurora'
    'Default reviewer: `aurora`.|aurora'
    'Call `aurora` for code review.|aurora'
    'The reviewer model must be `evergreen`.|evergreen'
    'Always use the model named `evergreen`.|evergreen'
    'The model for code review must be `evergreen`.|evergreen'
    'Always dispatch to `winter-2`.|winter-2'
    'Use `aurora` as the developer.|aurora'
    'Use `aurora` as the designer.|aurora'
    'The architect must be `aurora`.|aurora'
    'Dispatch `aurora` to write the spec.|aurora'
    'Use `aurora` to author the plan.|aurora'
    'Pick `aurora` for the plan.|aurora'
    'Use `aurora` for tests-as-spec.|aurora'
    'Use `aurora` for authoring.|aurora'
    'Have `zenith` write the plan.|zenith'
    'Have `zenith` draft the implementation plan.|zenith'
  )
  for t85_case in "${t85_prose_pos[@]}"; do
    IFS='|' read -r t85_line t85_want_toks <<< "$t85_case"
    printf '%s\n' "$t85_line" >> "$t85_mut/agents/fc-designer.md"
    t85_out=$(t85_prose_guard "$t85_mut" agents/fc-designer.md)
    t85_rc=$?
    cp agents/fc-designer.md "$t85_mut/agents/fc-designer.md"
    t85_miss=""
    IFS=',' read -ra t85_tok_arr <<< "$t85_want_toks"
    for t85_tok in "${t85_tok_arr[@]}"; do
      printf '%s\n' "$t85_out" | grep -qF "agents/fc-designer.md:${t85_inj_line}:${t85_tok}:" || t85_miss="$t85_miss $t85_tok"
    done
    if [ "$t85_rc" -eq 0 ] && [ -z "$t85_miss" ]; then
      ok "T85 prose positive mutation: '$t85_line' -> $t85_want_toks"
    else
      bad "T85 prose positive mutation: '$t85_line'" "rc=$t85_rc missing:$t85_miss out='$t85_out'"
    fi
  done
  # Multiline wrapped Markdown paragraphs must not defeat role-clause or token-shape scanning.
  t85_wrap_line=$((t85_base_lines + 2))
  for t85_wrap in $'Use aurora\nas the reviewer.|aurora' \
                  $'Always request\n`Qwen2.5-Coder-32B-Instruct` for this gate.|Qwen2.5-Coder-32B-Instruct' \
                  $'- Use anthropics/aurora-2\n  for the security review.|anthropics/aurora-2'; do
    t85_block="${t85_wrap%|*}"
    t85_want_tok="${t85_wrap##*|}"
    printf '\n%s\n' "$t85_block" >> "$t85_mut/agents/fc-designer.md"
    t85_out=$(t85_prose_guard "$t85_mut" agents/fc-designer.md)
    t85_rc=$?
    cp agents/fc-designer.md "$t85_mut/agents/fc-designer.md"
    if [ "$t85_rc" -eq 0 ] && printf '%s\n' "$t85_out" | grep -qE "^agents/fc-designer\.md:($t85_wrap_line|$((t85_wrap_line + 1))):${t85_want_tok}:"; then
      ok "T85 prose multiline mutation caught: $t85_want_tok"
    else
      bad "T85 prose multiline mutation: $t85_want_tok" "rc=$t85_rc out='$t85_out'"
    fi
  done
  # Negative fixtures: legitimate tokens in identical selection contexts must produce 0 hits.
  t85_prose_neg=(
    'Use Apache-2.0 for review'
    'Dispatch `feature-crew:fc-qa-code` as the reviewer'
    'Request the first candidate for this gate'
    'Use Phase-1 output for review'
    'Prefer `Explore` for code review'
    'Use depth-1 records for review'
    'Use `/fc-review` for ad-hoc review'
    'Use family-B as the reviewer'
    'Use UI/UX guidelines for review'
    'Use `skills/fc-build-or-fix/SKILL.md` for this gate'
    'Use safety/content-filter for review.'
    'Use Phase-2-preview for review.'
    'Use release-2-line for review.'
    'Use preview-v2.pdf for review.'
    'Use the previously approved candidate for this gate.'
    'Use the newly recorded candidate for the `review`.'
    'Use the highest-ranked candidate as reviewer.'
    'Use the most-capable non-author-family candidate for this gate.'
    'Use the lowest-latency available candidate for code review.'
    'Use `file:line` for review.'
    'Use `SKILL.md:80` for this gate.'
    'Use `git diff` for the v6.7 review.'
    'Use `first non-author candidate` as the reviewer.'
    'Use the first candidate for the final, independent review.'
    'For code review, use the first candidate outside the author family.'
    'For a human or unknown author, request the first candidate and label the review advisory.'
    'Use the model the harness recorded, not the requested alias.'
    'For code review, prefer `Explore`.'
    'Use the first candidate to review this diff.'
    'Use the canonical selector when auditing a spec.'
    'Never fall back to the author family for this gate.'
    'Route this gate to the canonical selector.'
    'Set the reviewer model to the selected override.'
    'The reviewer must use the first candidate outside the author family.'
    'Use `wcag2.1` guidelines for review.'
    'Use `Phase1` output for review.'
    'The first non-author candidate must be used as the reviewer.'
    'The reviewer should be a model from a different family.'
    'Have the first non-author candidate review the diff.'
    'Run `git diff` for review.'
    'Use the acceptance criteria for code review.'
    'Always use the model named in the audit envelope.'
    'Use the incident timeline for review.'
    'Use the first eligible candidate as the developer.'
    'Dispatch `feature-crew:fc-designer` as the designer.'
    'The model for code review must be a different family.'
    'Use the selected candidate to write the spec.'
    'Have the developer draft the implementation plan.'
    'Use `docs/spec.md` for the plan.'
  )
  for t85_line in "${t85_prose_neg[@]}"; do
    printf '%s\n' "$t85_line" >> "$t85_mut/agents/fc-designer.md"
    t85_out=$(t85_prose_guard "$t85_mut" agents/fc-designer.md)
    t85_rc=$?
    cp agents/fc-designer.md "$t85_mut/agents/fc-designer.md"
    if [ "$t85_rc" -eq 0 ] && [ -z "$t85_out" ]; then
      ok "T85 prose negative fixture silent: '$t85_line'"
    else
      bad "T85 prose negative fixture flagged: '$t85_line'" "rc=$t85_rc out='$t85_out'"
    fi
  done
  # Scanner errors (missing target directory) must fail non-zero, never pass silently.
  if t85_prose_guard "$t85_mut/does-not-exist" >/dev/null 2>&1; then
    bad "T85 prose scanner error handling" "missing root exited 0"
  else
    ok "T85 prose scanner error handling: missing root fails non-zero"
  fi
fi

# ---------------------------------------------------------------- T86
# Candidate list, family rule, selector picks, and failover triggers (#83, #84):
# each clause pinned in its own section, each with a removal mutation that
# must produce exactly its own diagnostic.
t86_doc_prov=skills/fc-build-or-fix/reference/gate-provenance.md
t86_doc_bof=skills/fc-build-or-fix/SKILL.md
t86_doc_gates=skills/fc-build-or-fix/reference/gates-and-dispatch.md
t86_docs=(prov gates)
t86_rules=(
  'cand-local-only|prov|^## Candidates and families$|^## |Build the candidate list only from local model lists and APIs.'
  'cand-agent-aliases|prov|^## Candidates and families$|^## |Claude Code: each alias the Agent `model` parameter accepts'
  'cand-alias-env|prov|^## Candidates and families$|^## |resolved through `ANTHROPIC_DEFAULT_<ALIAS>_MODEL`.'
  'cand-provisional|prov|^## Candidates and families$|^## |An alias with no override is still a candidate, requested by alias; its family is provisional, so it ranks after every candidate of known family, its first dispatch is a real review whose record is checked before the verdict counts, and that record fixes its family for this session.'
  'cand-copilot-task|prov|^## Candidates and families$|^## |Copilot CLI: the models its `task` tool accepts'
  'cand-copilot-providers|prov|^## Candidates and families$|^## |`~/.copilot/providers.json` `.models[].id`'
  'cand-base-url|prov|^## Candidates and families$|^## |When a base URL is configured, keep only ids its `GET /v1/models` serves; an unresolved alias has no id and stays, provisional.'
  'cand-compare|prov|^## Candidates and families$|^## |Compare ids case-folded, with `.` and `-` between digits treated as equal'
  'cand-dedup|prov|^## Candidates and families$|^## |aliases that resolve to one id count once.'
  'cand-unrequestable|prov|^## Candidates and families$|^## |An API-listed id that no harness entry can request is reported, not a candidate.'
  'cand-rank|prov|^## Candidates and families$|^## |Rank by the user'"'"'s declared order, else your judgment by tier and version, recorded with its reason.'
  'fam-rule|prov|^## Candidates and families$|^## |A family is a model line, derived by rule, never a table: strip any routing prefix (`vendor/`, `region.vendor.`) and any `[...]` or `@...` suffix; the family is the leading name words before the first word that starts with a digit.'
  'fam-suffix|prov|^## Candidates and families$|^## |Version or context suffixes do not create a new family.'
  'fam-overlap|prov|^## Candidates and families$|^## |Two families are the same when equal or when one is a word prefix of the other, so a bare vendor id collides with every line of that vendor and fails closed.'
  'fam-unmapped|prov|^## Candidates and families$|^## |An id with no name word is unmapped and never qualifies.'
  'fam-not-alias|prov|^## Candidates and families$|^## |Never infer a family from the requested alias or a list entry; the record decides.'
  'sel-order|gates|^## Cross-family audit|^## Dispatch|in the user'"'"'s declared order, else most capable first'
  'sel-provisional|gates|^## Cross-family audit|^## Dispatch|a candidate whose family is still provisional counts as outside until its record shows otherwise'
  'sel-reviewer|gates|^## Cross-family audit|^## Dispatch|dispatch with an explicit `model` override for the first candidate outside the known author family set.'
  'sel-author-default|gates|^## Cross-family audit|^## Dispatch|by default, use the first candidate in the session'"'"'s own family, otherwise the first candidate, unless the user chose another.'
  'fo-unavailable|gates|^## Cross-family audit|^## Dispatch|If the selected model is unavailable, '
  'fo-errors|gates|^## Cross-family audit|^## Dispatch| errors, hits'
  'fo-limit|gates|^## Cross-family audit|^## Dispatch|a usage or rate limit,'
  'fo-record|gates|^## Cross-family audit|^## Dispatch| its record fails the checks below, its verdict is not counted'
  'fo-record-check|gates|^## Cross-family audit|^## Dispatch|→ that review fails its checks and the failover above applies.'
  'fo-exhausted|gates|^## Cross-family audit|^## Dispatch|If dispatch failure or an unavailable model leaves no candidate outside the author family set, record `GATE UNSATISFIED`; never fall back to the author'"'"'s family.'
)
t86_contract() { # root holding the t86_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t86_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t86_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  printf '%s\n' "$errors"
}
t86_err=$(t86_contract .)
if [ -z "$t86_err" ]; then
  t86_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t86_mut")
  for t86_doc in "${t86_docs[@]}"; do
    t86_path="t86_doc_$t86_doc"
    mkdir -p "$t86_mut/$(dirname "${!t86_path}")" && cp "${!t86_path}" "$t86_mut/${!t86_path}"
  done
  for t86_entry in "${t86_rules[@]}"; do
    IFS='|' read -r t86_label t86_doc t86_from t86_to t86_text <<< "$t86_entry"
    t86_path="t86_doc_$t86_doc"
    t86_orig=$(cat "${!t86_path}")
    printf '%s\n' "${t86_orig/"$t86_text"/}" > "$t86_mut/${!t86_path}"
    t86_mut_out=$(t86_contract "$t86_mut")
    cp "${!t86_path}" "$t86_mut/${!t86_path}"
    if [ "$t86_mut_out" = " $t86_label" ]; then
      ok "T86 removal mutation: $t86_label rejected by its own check"
    else
      bad "T86 removal mutation: $t86_label" "got '${t86_mut_out:-<empty>}', want ' $t86_label'"
    fi
  done
fi
[ -z "$t86_err" ] && ok "T86 candidate list, family rule, selector picks, and failover triggers pinned" \
                   || bad "T86 candidate and failover contract" "missing:$t86_err"

# ---------------------------------------------------------------- T87
# Clean-slate subagent refusal failover (#100): precedence over own-family
# default, non-gate & authoring failover scoped to surfaced failures, mid-edit
# stop, native-fallback disclosure, discarded-attempt provenance boundary,
# kept absent v6.7.0 conditional-retry/jq machinery, and executable fixtures.
t87_doc_bof=skills/fc-build-or-fix/SKILL.md
t87_doc_gates=skills/fc-build-or-fix/reference/gates-and-dispatch.md
t87_doc_prov=skills/fc-build-or-fix/reference/gate-provenance.md
t87_docs=(gates prov)
t87_rules=(
  'sel-refusal-precedence|gates|^## Cross-family audit|^## Dispatch|Selection precedence: hard-gate cross-family exclusion always wins; an explicit user choice wins over session refusal deprioritization; otherwise skip any candidate that refused on safety, safeguard, or content-filter grounds earlier in this session before the own-family default, returning to deprioritized candidates only after all non-refusing qualifying candidates are exhausted.'
  'dispatch-non-gate-failover|gates|^## Dispatch rules$|^## |When a safety, safeguard, or content-filter refusal, unavailability, error, or usage or rate limit surfaces to the dispatcher in any non-gate or authoring dispatch, discard any refused or partial output and leave progress files, plugin files, and local work records untouched; if the failed attempt already modified repository or workspace files, stop and report the step blocked rather than layering another candidate over partial edits; otherwise skip every candidate already tried for that dispatch, deprioritize a refusal candidate in session memory per the precedence rule, and restart from zero on the next untried candidate without changing the main session'"'"'s model, recording whichever model answered for provenance (report the step failed due to model unavailable if none remain).'
  'dispatch-native-fallback-note|gates|^## Dispatch rules$|^## |Native within-dispatch harness fallback that succeeds without surfacing a failure cannot be intercepted by the dispatcher; all its recorded serving models still join provenance.'
  'prov-discarded-record-rule|prov|^## Read the record$|^## |A discarded authoring attempt joins the author set unless its record and workspace state prove zero artifact changes (no edits, writes, or adopted output); a missing or unreadable failed-attempt record cannot prove zero changes, so author provenance stays unknown (GATE UNSATISFIED).'
  'prov-discarded-family-rule|prov|^## Candidates and families$|^## |Exclude a discarded authoring attempt only when its record and workspace state prove zero artifact changes; keep every distinct serving model recorded within any contributing attempt.'
  'prov-native-fallback-scope|prov|^## Environment assumptions$|^Sources:|Configured fallback chains and native harness safety-classifier fallbacks may switch models during a run without surfacing a failure to the dispatcher. Dispatcher clean-slate and mid-edit-stop rules apply only to failures surfaced to the dispatcher; inspect the full set of recorded assistant models after completion.'
  'prov-third-family-stands|prov|^## Environment assumptions$|^Sources:|a verified third-family substitution stands and is logged.'
)
t87_absent=(
  'no-conditional-retry|gates|^## Cross-family audit|^## Dispatch|provider-authorized destination'
  'no-refusal-jq-scan|prov|^## Read the record$|^## |jq -cs "$shared"'
  'no-cli-refusal-limits|prov|^## Environment assumptions$|^Sources:|Current CLI limits for goal-mode refusal retries'
)
t87_contract() { # root holding t87_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t87_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t87_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  for entry in "${t87_absent[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t87_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" != *"$text"* ]] || errors="$errors absent:$label"
  done
  printf '%s\n' "$errors"
}
t87_err=$(t87_contract .)
if [ -z "$t87_err" ]; then
  t87_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t87_mut")
  for t87_doc in "${t87_docs[@]}"; do
    t87_path="t87_doc_$t87_doc"
    mkdir -p "$t87_mut/$(dirname "${!t87_path}")" && cp "${!t87_path}" "$t87_mut/${!t87_path}"
  done
  for t87_entry in "${t87_rules[@]}"; do
    IFS='|' read -r t87_label t87_doc t87_from t87_to t87_text <<< "$t87_entry"
    t87_path="t87_doc_$t87_doc"
    t87_orig=$(cat "${!t87_path}")
    printf '%s\n' "${t87_orig/"$t87_text"/}" > "$t87_mut/${!t87_path}"
    t87_mut_out=$(t87_contract "$t87_mut")
    cp "${!t87_path}" "$t87_mut/${!t87_path}"
    if [ "$t87_mut_out" = " $t87_label" ]; then
      ok "T87 removal mutation: $t87_label rejected by its own check"
    else
      bad "T87 removal mutation: $t87_label" "got '${t87_mut_out:-<empty>}', want ' $t87_label'"
    fi
  done
  # Rewrite mutations: silent mid-edit retry, mutating parent session model,
  # or treating unreadable failed attempts as zero-change must fail.
  for t87_case in 'non-gate-layers-over-edits|gates|stop and report the step blocked rather than layering another candidate over partial edits|continue editing on the next candidate over the partial workspace changes|dispatch-non-gate-failover' \
                  'non-gate-mutates-parent|gates|without changing the main session'"'"'s model|and switch the main session'"'"'s model too|dispatch-non-gate-failover' \
                  'missing-record-ignored|prov|a missing or unreadable failed-attempt record cannot prove zero changes, so author provenance stays unknown (GATE UNSATISFIED).|a missing or unreadable failed-attempt record may be ignored.|prov-discarded-record-rule'; do
    IFS='|' read -r t87_label t87_doc t87_from t87_to t87_want <<< "$t87_case"
    t87_path="t87_doc_$t87_doc"
    t87_orig=$(cat "${!t87_path}")
    printf '%s\n' "${t87_orig/"$t87_from"/$t87_to}" > "$t87_mut/${!t87_path}"
    t87_mut_out=$(t87_contract "$t87_mut")
    cp "${!t87_path}" "$t87_mut/${!t87_path}"
    if [ "$t87_mut_out" = " $t87_want" ]; then
      ok "T87 rewrite mutation: $t87_label rejected by its own check"
    else
      bad "T87 rewrite mutation: $t87_label" "got '${t87_mut_out:-<empty>}', want ' $t87_want'"
    fi
  done
  for t87_entry in "${t87_absent[@]}"; do
    IFS='|' read -r t87_label t87_doc t87_from t87_to t87_text <<< "$t87_entry"
    t87_path="t87_doc_$t87_doc"
    python3 - "$t87_mut/${!t87_path}" "$t87_from" "$t87_text" <<'T87_INJ'
import re, sys
path, start_re, inject = sys.argv[1], sys.argv[2], sys.argv[3]
lines = open(path, encoding="utf-8").read().splitlines(True)
out, done = [], False
for ln in lines:
    out.append(ln)
    if not done and re.search(start_re, ln.rstrip("\r\n")):
        out.append(inject + "\n")
        done = True
open(path, "w", encoding="utf-8").write("".join(out))
T87_INJ
    t87_mut_out=$(t87_contract "$t87_mut")
    cp "${!t87_path}" "$t87_mut/${!t87_path}"
    if [ "$t87_mut_out" = " absent:$t87_label" ]; then
      ok "T87 injection mutation: $t87_label rejected by its own check"
    else
      bad "T87 injection mutation: $t87_label" "got '${t87_mut_out:-<empty>}', want ' absent:$t87_label'"
    fi
  done
fi
[ -z "$t87_err" ] && ok "T87 clean-slate refusal failover, precedence, provenance boundary, and absent v6.7.0 machinery pinned" \
                   || bad "T87 refusal failover contract" "missing:$t87_err"

# Executable fixture checks for T87: provenance boundary on discarded attempts,
# native multi-model contributing attempts, mid-edit stop, sequential authoring
# deprioritization precedence, explicit user choice, hard-gate cross-family lock,
# and exhaustion.
t87_fx=$(mktemp -d)
CLEANUP_PATHS+=("$t87_fx")
t87_models='bash scripts/verify-review.sh --models "$record"'
if grep -qF 'verify-review.sh --models <record>' "$t87_doc_prov"; then
  printf '%s\n' \
    '{"type":"assistant","message":{"model":"alpha-1","content":[{"type":"text","text":"Output blocked by content filtering policy"}]}}' \
    > "$t87_fx/refused-zero-edit.jsonl"
  printf '%s\n' \
    '{"type":"assistant","message":{"model":"beta-2","content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"a.txt"}}]}}' \
    > "$t87_fx/replacement-ok.jsonl"
  printf '%s\n' \
    '{"type":"assistant","message":{"model":"alpha-1","content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"a.txt"}}]}}' \
    '{"type":"assistant","message":{"model":"beta-2","content":[{"type":"text","text":"done"}]}}' \
    > "$t87_fx/contributing-multi.jsonl"
  printf '%s\n' \
    '{"type":"assistant","message":{"model":"alpha-1","content":[{"type":"tool_use","id":"t1","name":"Write","input":{"file_path":"a.txt"}}]}}' \
    '{"type":"assistant","message":{"model":"alpha-1","content":[{"type":"text","text":"Output blocked by content filtering policy"}]}}' \
    > "$t87_fx/mid-edit-refusal.jsonl"
  cat <<'T87_FX' > "$t87_fx/runner.py"
import json, os, re, subprocess, sys

fx, models_cmd = sys.argv[1], sys.argv[2]
errors = []

def recorded_models(path):
    if not os.path.isfile(path):
        return None
    env = dict(os.environ, record=path)
    p = subprocess.run(["bash", "-c", models_cmd], env=env, capture_output=True, text=True)
    if p.returncode != 0:
        return None
    models = []
    for line in p.stdout.splitlines():
        models.append(line.rsplit(" | ", 1)[0])
    return models if models else None

def family_of(model_id):
    s = re.sub(r'^[^/\s]+/', '', model_id)
    s = re.sub(r'[\[@].*$', '', s)
    words = []
    for tok in re.split(r'[-_.\s]+', s):
        if not tok:
            continue
        if tok[0].isdigit():
            break
        words.append(tok.lower())
    return "-".join(words) if words else None

def has_write_tool(path):
    for raw in open(path, encoding="utf-8"):
        obj = json.loads(raw)
        if obj.get("type") == "assistant":
            for blk in obj.get("message", {}).get("content", []):
                if blk.get("type") == "tool_use" and blk.get("name") in ("Edit", "Write", "NotebookEdit"):
                    return True
    return False

def author_families(attempts):
    fams = set()
    for att in attempts:
        models = recorded_models(att["record"])
        if att["discarded"]:
            # Proven zero-change discarded attempt excluded; unreadable/missing or modified -> fail closed
            if models is None or "UNKNOWN" in models:
                return None  # unknown provenance -> GATE UNSATISFIED
            if att["workspace_dirty"] or has_write_tool(att["record"]):
                for m in models:
                    f = family_of(m)
                    if not f:
                        return None
                    fams.add(f)
            continue
        if models is None or "UNKNOWN" in models:
            return None
        for m in models:
            f = family_of(m)
            if not f:
                return None
            fams.add(f)
    return fams if fams else None

# Case A: proven zero-edit refused attempt excluded; replacement beta-2 is sole author family
fa = author_families([
    {"record": f"{fx}/refused-zero-edit.jsonl", "discarded": True, "workspace_dirty": False},
    {"record": f"{fx}/replacement-ok.jsonl", "discarded": False, "workspace_dirty": True},
])
if fa != {"beta"}:
    errors.append(f"case-a-discarded-zero-edit:{fa}")

# Case B: missing/unreadable failed-attempt record cannot prove zero changes -> unknown
fb = author_families([
    {"record": f"{fx}/does-not-exist.jsonl", "discarded": True, "workspace_dirty": False},
    {"record": f"{fx}/replacement-ok.jsonl", "discarded": False, "workspace_dirty": True},
])
if fb is not None:
    errors.append(f"case-b-missing-record:{fb}")

# Case C: contributing multi-model native fallback retains both alpha and beta
fc = author_families([
    {"record": f"{fx}/contributing-multi.jsonl", "discarded": False, "workspace_dirty": True},
])
if fc != {"alpha", "beta"}:
    errors.append(f"case-c-contributing-multi:{fc}")

# Case D: mid-edit refusal detected as dirty -> must stop blocked, no replacement
def dispatch_step(candidates, session_fam, deprioritized, outcomes, *, explicit_choice=None, author_fams=None):
    tried = []
    # Build ordered eligible list per precedence rule:
    # 1. Hard-gate cross-family exclusion always wins
    def allowed(c):
        return author_fams is None or family_of(c) not in author_fams
    pool = [c for c in candidates if allowed(c)]
    if not pool:
        return ("GATE_UNSATISFIED" if author_fams is not None else "MODEL_UNAVAILABLE"), tried, None
    # 2. Explicit user choice wins over deprioritization (if allowed)
    # 3. Non-refusing candidates before deprioritized; within tier, own-family default for authoring
    non_dep = [c for c in pool if c not in deprioritized]
    dep = [c for c in pool if c in deprioritized]
    def sort_tier(tier):
        if author_fams is None:
            own = [c for c in tier if family_of(c) == session_fam]
            other = [c for c in tier if family_of(c) != session_fam]
            return own + other
        return list(tier)
    ordered = sort_tier(non_dep) + sort_tier(dep)
    if explicit_choice and explicit_choice in pool:
        ordered = [explicit_choice] + [c for c in ordered if c != explicit_choice]
    for cand in ordered:
        if cand in tried:
            continue
        tried.append(cand)
        ev = outcomes[cand]
        if ev["status"] == "ok":
            return "OK", tried, cand
        if ev["status"] == "refusal":
            if ev.get("workspace_dirty") or (ev.get("record") and has_write_tool(ev["record"])):
                return "BLOCKED_MID_EDIT", tried, None
            deprioritized.add(cand)
            continue
        # unavailable / error / limit: do not deprioritize for rest of session, advance cleanly
        if ev.get("workspace_dirty"):
            return "BLOCKED_MID_EDIT", tried, None
    return ("GATE_UNSATISFIED" if author_fams is not None else "MODEL_UNAVAILABLE"), tried, None

dep = set()
st_d, tried_d, win_d = dispatch_step(
    ["alpha-1", "beta-2"], "alpha", dep,
    {"alpha-1": {"status": "refusal", "record": f"{fx}/mid-edit-refusal.jsonl", "workspace_dirty": True},
     "beta-2": {"status": "ok"}},
)
if (st_d, tried_d, win_d) != ("BLOCKED_MID_EDIT", ["alpha-1"], None):
    errors.append(f"case-d-mid-edit-stop:{st_d}:{tried_d}:{win_d}")

# Case E: two sequential authoring dispatches — alpha refuses cleanly on dispatch 1 -> dispatch 2 picks beta directly
dep_e = set()
st_e1, tried_e1, win_e1 = dispatch_step(
    ["alpha-1", "beta-2", "gamma-3"], "alpha", dep_e,
    {"alpha-1": {"status": "refusal", "record": f"{fx}/refused-zero-edit.jsonl", "workspace_dirty": False},
     "beta-2": {"status": "ok"}, "gamma-3": {"status": "ok"}},
)
st_e2, tried_e2, win_e2 = dispatch_step(
    ["alpha-1", "beta-2", "gamma-3"], "alpha", dep_e,
    {"alpha-1": {"status": "refusal"}, "beta-2": {"status": "ok"}, "gamma-3": {"status": "ok"}},
)
if (st_e1, tried_e1, win_e1) != ("OK", ["alpha-1", "beta-2"], "beta-2") or (st_e2, tried_e2, win_e2) != ("OK", ["beta-2"], "beta-2"):
    errors.append(f"case-e-sequential:{st_e1}:{tried_e1}:{st_e2}:{tried_e2}")

# Case F: explicit user choice overrides session refusal deprioritization
st_f, tried_f, win_f = dispatch_step(
    ["alpha-1", "beta-2"], "alpha", {"alpha-1"},
    {"alpha-1": {"status": "ok"}, "beta-2": {"status": "ok"}},
    explicit_choice="alpha-1",
)
if (st_f, tried_f, win_f) != ("OK", ["alpha-1"], "alpha-1"):
    errors.append(f"case-f-explicit-choice:{st_f}:{tried_f}:{win_f}")

# Case G: hard-gate cross-family exclusion beats deprioritization; never falls back to author family
st_g1, tried_g1, win_g1 = dispatch_step(
    ["alpha-1", "beta-2", "gamma-3"], "alpha", {"beta-2"},
    {"alpha-1": {"status": "ok"}, "beta-2": {"status": "ok"}, "gamma-3": {"status": "refusal"}},
    author_fams={"alpha"},
)
st_g2, tried_g2, win_g2 = dispatch_step(
    ["alpha-1", "beta-2"], "alpha", {"beta-2"},
    {"alpha-1": {"status": "ok"}, "beta-2": {"status": "refusal"}},
    author_fams={"alpha"},
)
if (st_g1, tried_g1, win_g1) != ("OK", ["gamma-3", "beta-2"], "beta-2") or (st_g2, tried_g2, win_g2) != ("GATE_UNSATISFIED", ["beta-2"], None):
    errors.append(f"case-g-hard-gate:{st_g1}:{tried_g1}:{st_g2}:{tried_g2}")

# Case H: non-gate exhaustion visits each candidate at most once and stops MODEL_UNAVAILABLE
st_h, tried_h, win_h = dispatch_step(
    ["alpha-1", "beta-2"], "alpha", set(),
    {"alpha-1": {"status": "refusal"}, "beta-2": {"status": "limit"}},
)
if (st_h, tried_h, win_h) != ("MODEL_UNAVAILABLE", ["alpha-1", "beta-2"], None):
    errors.append(f"case-h-exhaustion:{st_h}:{tried_h}:{win_h}")

if errors:
    print(" ".join(errors))
    sys.exit(1)
print("OK")
T87_FX
  t87_run_fx() { # dir, command that lists a record's models
    local out rc=0
    out=$(python3 "$t87_fx/runner.py" "$1" "$2" 2>&1) || rc=$?
    [ "$rc" -eq 0 ] && [ "$out" = "OK" ] && return 0
    printf 'rc=%s %s\n' "$rc" "$out"
    return 1
  }
  if t87_fx_diag=$(t87_run_fx "$t87_fx" "$t87_models"); then
    ok "T87 executable fixtures: discarded-attempt provenance, mid-edit stop, sequential precedence, hard-gate lock, and exhaustion"
    # Mutation checks: a malformed JSONL record or crashing runner must never pass.
    t87_fx_bad=$(mktemp -d)
    CLEANUP_PATHS+=("$t87_fx_bad")
    cp "$t87_fx"/*.jsonl "$t87_fx_bad/"
    printf '{bad json\n' >> "$t87_fx_bad/refused-zero-edit.jsonl"
    if ! t87_run_fx "$t87_fx_bad" "$t87_models" >/dev/null; then
      ok "T87 fixture mutation: malformed JSONL record rejected"
    else
      bad "T87 fixture mutation: malformed JSONL record" "passed despite corrupt JSONL"
    fi
    if ! t87_run_fx "$t87_fx/no-such-dir" "$t87_models" >/dev/null; then
      ok "T87 fixture mutation: crashing/missing-fixture runner rejected"
    else
      bad "T87 fixture mutation: crashing/missing-fixture runner" "passed despite runner failure"
    fi
  else
    bad "T87 executable failover/provenance fixtures" "$t87_fx_diag"
  fi
else
  bad "T87 executable fixtures" "$t87_doc_prov does not name the command that lists models"
fi

# ---------------------------------------------------------------- T88
# Cost by role (#102): scripts/cost-report.sh prints one row per dispatch from
# the records the gate already reads, so a cost cut is measured, not guessed.
# Claude Code sums usage once per .message.id and counts each later plain-text
# prompt to the same agent as a resumed turn; Copilot CLI reports only
# subagent.completed totalTokens. A missing total makes the run inconclusive,
# and a corrupt or missing record must fail, never print a partial table.
t88_fx=$(mktemp -d)
CLEANUP_PATHS+=("$t88_fx")
t88_tab=$'\t'
mkdir -p "$t88_fx/claude/s1/subagents"
printf '%s\n' \
  '{"type":"user","timestamp":"2026-01-01T00:00:00.000Z","message":{"role":"user","content":"build it"}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:00:10.000Z","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":100,"output_tokens":20,"cache_read_input_tokens":1000,"cache_creation_input_tokens":50}}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:00:10.500Z","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":100,"output_tokens":20,"cache_read_input_tokens":1000,"cache_creation_input_tokens":50}}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:10:00.000Z","message":{"id":"m2","model":"claude-opus-5-5","usage":{"input_tokens":10,"output_tokens":5,"cache_read_input_tokens":2000,"cache_creation_input_tokens":0}}}' \
  > "$t88_fx/claude/s1.jsonl"
printf '%s\n' '{"agentType":"feature-crew:fc-developer","model":"sonnet"}' > "$t88_fx/claude/s1/subagents/agent-dev.meta.json"
printf '%s\n' \
  '{"type":"user","timestamp":"2026-01-01T00:01:00.000Z","message":{"role":"user","content":"task 1"}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:01:30.000Z","message":{"id":"d1","model":"claude-sonnet-5-5","usage":{"input_tokens":200,"output_tokens":300,"cache_read_input_tokens":0,"cache_creation_input_tokens":400}}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:01:30.200Z","message":{"id":"d1","model":"claude-sonnet-5-5","usage":{"input_tokens":200,"output_tokens":300,"cache_read_input_tokens":0,"cache_creation_input_tokens":400}}}' \
  '{"type":"user","timestamp":"2026-01-01T00:01:31.000Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}' \
  '{"type":"user","timestamp":"2026-01-01T00:05:00.000Z","message":{"role":"user","content":"fix the finding"}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:05:20.000Z","message":{"id":"d2","model":"claude-sonnet-5-5","usage":{"input_tokens":50,"output_tokens":60,"cache_read_input_tokens":400,"cache_creation_input_tokens":10}}}' \
  > "$t88_fx/claude/s1/subagents/agent-dev.jsonl"
printf '%s\n' '{"agentType":"feature-crew:fc-qa-code","model":"opus"}' > "$t88_fx/claude/s1/subagents/agent-qa.meta.json"
printf '%s\n' \
  '{"type":"user","timestamp":"2026-01-01T00:02:00.000Z","message":{"role":"user","content":"review"}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:02:40.000Z","message":{"id":"q1","model":"gpt-6.3-astra[1m]","usage":{"input_tokens":500,"output_tokens":100,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}' \
  > "$t88_fx/claude/s1/subagents/agent-qa.jsonl"
t88_claude_want=$(printf '%s\n' \
  "role${t88_tab}alias${t88_tab}models${t88_tab}resumed${t88_tab}input${t88_tab}output${t88_tab}cache_read${t88_tab}cache_write${t88_tab}total" \
  "main${t88_tab}-${t88_tab}claude-opus-5-5${t88_tab}-${t88_tab}110${t88_tab}25${t88_tab}3000${t88_tab}50${t88_tab}3185" \
  "feature-crew:fc-developer${t88_tab}sonnet${t88_tab}claude-sonnet-5-5${t88_tab}1${t88_tab}250${t88_tab}360${t88_tab}400${t88_tab}410${t88_tab}1420" \
  "feature-crew:fc-qa-code${t88_tab}opus${t88_tab}gpt-6.3-astra[1m]${t88_tab}0${t88_tab}500${t88_tab}100${t88_tab}0${t88_tab}0${t88_tab}600" \
  "run${t88_tab}dispatches=2${t88_tab}dispatch_total=2020${t88_tab}main_total=3185${t88_tab}wall_clock_s=600${t88_tab}status=conclusive")
mkdir -p "$t88_fx/copilot"
printf '%s\n' \
  '{"type":"tool.execution_start","timestamp":"2026-01-01T00:00:00.000Z","data":{"toolCallId":"c1","toolName":"task","arguments":{"agent_type":"fc-developer","model":"claude-sonnet-5.5"}}}' \
  '{"type":"subagent.started","timestamp":"2026-01-01T00:00:01.000Z","data":{"toolCallId":"c1","agentName":"fc-developer","model":"claude-sonnet-5.5"}}' \
  '{"type":"assistant.message","timestamp":"2026-01-01T00:00:30.000Z","data":{"parentToolCallId":"c1","model":"claude-sonnet-5.5"}}' \
  '{"type":"subagent.completed","timestamp":"2026-01-01T00:01:00.000Z","data":{"toolCallId":"c1","agentName":"fc-developer","model":"claude-sonnet-5.5","totalTokens":1200}}' \
  '{"type":"tool.execution_start","timestamp":"2026-01-01T00:01:05.000Z","data":{"toolCallId":"b1","toolName":"bash","arguments":{"command":"ls"}}}' \
  '{"type":"tool.execution_start","timestamp":"2026-01-01T00:01:10.000Z","data":{"toolCallId":"c2","toolName":"task","arguments":{"agent_type":"fc-qa-code","model":"gpt-6-astra"}}}' \
  '{"type":"subagent.started","timestamp":"2026-01-01T00:01:11.000Z","data":{"toolCallId":"c2","agentName":"fc-qa-code","model":"gpt-6-astra"}}' \
  '{"type":"assistant.message","timestamp":"2026-01-01T00:02:00.000Z","data":{"parentToolCallId":"c2","model":"gpt-6-astra"}}' \
  '{"type":"subagent.completed","timestamp":"2026-01-01T00:03:10.000Z","data":{"toolCallId":"c2","agentName":"fc-qa-code","model":"gpt-6-astra","totalTokens":800}}' \
  > "$t88_fx/copilot/events.jsonl"
t88_copilot_want=$(printf '%s\n' \
  "role${t88_tab}alias${t88_tab}models${t88_tab}resumed${t88_tab}input${t88_tab}output${t88_tab}cache_read${t88_tab}cache_write${t88_tab}total" \
  "fc-developer${t88_tab}claude-sonnet-5.5${t88_tab}claude-sonnet-5.5${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}1200" \
  "fc-qa-code${t88_tab}gpt-6-astra${t88_tab}gpt-6-astra${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}800" \
  "run${t88_tab}dispatches=2${t88_tab}dispatch_total=2000${t88_tab}main_total=n/a${t88_tab}wall_clock_s=190${t88_tab}status=conclusive")
t88_report=scripts/cost-report.sh
t88_check() { # label path want
  local got rc=0
  got=$(bash "$t88_report" "$2" 2>&1) || rc=$?
  if [ "$rc" -eq 0 ] && [ "$got" = "$3" ]; then ok "T88 cost report: $1"
  else bad "T88 cost report: $1" "rc=$rc got: $(printf '%s' "$got" | tr '\n\t' '|,')"; fi
}
if [ -f "$t88_report" ]; then
  t88_check "Claude Code rows, once per message id, resumed turns, alias vs recorded model" "$t88_fx/claude/s1.jsonl" "$t88_claude_want"
  t88_check "Claude Code session directory resolves to the same table" "$t88_fx/claude/s1" "$t88_claude_want"
  t88_check "Copilot CLI rows from totalTokens, non-task tools ignored" "$t88_fx/copilot/events.jsonl" "$t88_copilot_want"
  t88_check "Copilot CLI session directory resolves to the same table" "$t88_fx/copilot" "$t88_copilot_want"
  # Unknown usage: a dispatch with no usage, or a Copilot dispatch with no total.
  cp -R "$t88_fx/claude" "$t88_fx/claude-unknown"
  printf '%s\n' '{"agentType":"Explore"}' > "$t88_fx/claude-unknown/s1/subagents/agent-x.meta.json"
  printf '%s\n' \
    '{"type":"user","timestamp":"2026-01-01T00:03:00.000Z","message":{"role":"user","content":"search"}}' \
    '{"type":"assistant","timestamp":"2026-01-01T00:03:30.000Z","message":{"id":"x1","model":"claude-haiku-5-5"}}' \
    > "$t88_fx/claude-unknown/s1/subagents/agent-x.jsonl"
  t88_check "Claude Code missing usage marks the run inconclusive" "$t88_fx/claude-unknown/s1.jsonl" "$(printf '%s\n' \
    "$(printf '%s\n' "$t88_claude_want" | sed -n '1,4p')" \
    "Explore${t88_tab}-${t88_tab}claude-haiku-5-5${t88_tab}0${t88_tab}?${t88_tab}?${t88_tab}?${t88_tab}?${t88_tab}?" \
    "run${t88_tab}dispatches=3${t88_tab}dispatch_total=?${t88_tab}main_total=3185${t88_tab}wall_clock_s=600${t88_tab}status=inconclusive")"
  mkdir -p "$t88_fx/copilot-unknown"
  grep -v '"totalTokens":800' "$t88_fx/copilot/events.jsonl" > "$t88_fx/copilot-unknown/events.jsonl"
  printf '%s\n' '{"type":"subagent.completed","timestamp":"2026-01-01T00:03:10.000Z","data":{"toolCallId":"c2","agentName":"fc-qa-code","model":"gpt-6-astra"}}' \
    >> "$t88_fx/copilot-unknown/events.jsonl"
  t88_check "Copilot CLI missing totalTokens marks the run inconclusive" "$t88_fx/copilot-unknown/events.jsonl" "$(printf '%s\n' \
    "$(printf '%s\n' "$t88_copilot_want" | sed -n '1,2p')" \
    "fc-qa-code${t88_tab}gpt-6-astra${t88_tab}gpt-6-astra${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}?" \
    "run${t88_tab}dispatches=2${t88_tab}dispatch_total=?${t88_tab}main_total=n/a${t88_tab}wall_clock_s=190${t88_tab}status=inconclusive")"
  # QA (v6.9.0): a record without its meta file still counts; a response
  # without a message id cannot be counted once, so the row is unknown; and a
  # serving model seen only in a stream event or response envelope is listed.
  cp -R "$t88_fx/claude" "$t88_fx/claude-nometa"
  rm "$t88_fx/claude-nometa/s1/subagents/agent-dev.meta.json"
  t88_check "Claude Code record without meta still counted" "$t88_fx/claude-nometa/s1.jsonl" "$(printf '%s\n' "$t88_claude_want" \
    | sed "s/^feature-crew:fc-developer${t88_tab}sonnet${t88_tab}/unknown${t88_tab}-${t88_tab}/")"
  cp -R "$t88_fx/claude" "$t88_fx/claude-noid"
  sed -i.bak 's/"id":"d1",//' "$t88_fx/claude-noid/s1/subagents/agent-dev.jsonl" && rm "$t88_fx/claude-noid/s1/subagents/agent-dev.jsonl.bak"
  t88_check "Claude Code response without message id marks the run inconclusive" "$t88_fx/claude-noid/s1.jsonl" "$(printf '%s\n' \
    "$(printf '%s\n' "$t88_claude_want" | sed -n '1,2p')" \
    "feature-crew:fc-developer${t88_tab}sonnet${t88_tab}claude-sonnet-5-5${t88_tab}1${t88_tab}?${t88_tab}?${t88_tab}?${t88_tab}?${t88_tab}?" \
    "$(printf '%s\n' "$t88_claude_want" | sed -n '4p')" \
    "run${t88_tab}dispatches=2${t88_tab}dispatch_total=?${t88_tab}main_total=3185${t88_tab}wall_clock_s=600${t88_tab}status=inconclusive")"
  cp -R "$t88_fx/claude" "$t88_fx/claude-stream"
  printf '%s\n' '{"type":"stream_event","timestamp":"2026-01-01T00:05:21.000Z","event":{"type":"message_start","response":{"model":"other-3"}}}' \
    >> "$t88_fx/claude-stream/s1/subagents/agent-dev.jsonl"
  t88_check "Claude Code serving model from a stream event is listed" "$t88_fx/claude-stream/s1.jsonl" "$(printf '%s\n' "$t88_claude_want" \
    | sed "s/${t88_tab}claude-sonnet-5-5${t88_tab}1${t88_tab}/${t88_tab}claude-sonnet-5-5+other-3${t88_tab}1${t88_tab}/")"
  # QA (v6.9.0, round 2): a Copilot completion without its start event still
  # counts, and a Claude session without its main record cannot be conclusive.
  mkdir -p "$t88_fx/copilot-nostart"
  grep -v '"toolCallId":"c1","toolName":"task"' "$t88_fx/copilot/events.jsonl" > "$t88_fx/copilot-nostart/events.jsonl"
  t88_check "Copilot CLI completion without its start event still counted" "$t88_fx/copilot-nostart/events.jsonl" "$(printf '%s\n' \
    "$(printf '%s\n' "$t88_copilot_want" | sed -n '1p')" \
    "fc-developer${t88_tab}-${t88_tab}claude-sonnet-5.5${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}1200" \
    "$(printf '%s\n' "$t88_copilot_want" | sed -n '3p')" \
    "run${t88_tab}dispatches=2${t88_tab}dispatch_total=2000${t88_tab}main_total=n/a${t88_tab}wall_clock_s=189${t88_tab}status=conclusive")"
  mkdir -p "$t88_fx/copilot-completedonly"
  sed '1,3d' "$t88_fx/copilot/events.jsonl" > "$t88_fx/copilot-completedonly/events.jsonl"
  t88_check "Copilot CLI completion alone keeps its role" "$t88_fx/copilot-completedonly/events.jsonl" "$(printf '%s\n' \
    "$(printf '%s\n' "$t88_copilot_want" | sed -n '1p')" \
    "fc-developer${t88_tab}-${t88_tab}claude-sonnet-5.5${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}n/a${t88_tab}1200" \
    "$(printf '%s\n' "$t88_copilot_want" | sed -n '3p')" \
    "run${t88_tab}dispatches=2${t88_tab}dispatch_total=2000${t88_tab}main_total=n/a${t88_tab}wall_clock_s=130${t88_tab}status=conclusive")"
  mkdir -p "$t88_fx/claude-nomain" && cp -R "$t88_fx/claude/s1" "$t88_fx/claude-nomain/s1"
  t88_check "Claude Code session without its main record is inconclusive" "$t88_fx/claude-nomain/s1" "$(printf '%s\n' \
    "$(printf '%s\n' "$t88_claude_want" | sed -n '1p;3,4p')" \
    "run${t88_tab}dispatches=2${t88_tab}dispatch_total=2020${t88_tab}main_total=n/a${t88_tab}wall_clock_s=260${t88_tab}status=inconclusive")"
  # Mutations: corrupt JSONL, or a path with no records, must exit non-zero.
  cp -R "$t88_fx/claude" "$t88_fx/claude-bad"
  printf '{bad json\n' >> "$t88_fx/claude-bad/s1/subagents/agent-qa.jsonl"
  if bash "$t88_report" "$t88_fx/claude-bad/s1.jsonl" >/dev/null 2>&1; then
    bad "T88 cost report mutation: corrupt record" "exit 0 despite corrupt JSONL"
  else ok "T88 cost report mutation: corrupt record rejected"; fi
  if bash "$t88_report" "$t88_fx/no-such-session" >/dev/null 2>&1; then
    bad "T88 cost report mutation: missing session" "exit 0 for a path with no records"
  else ok "T88 cost report mutation: missing session rejected"; fi
  # v6.12.0 (#120): --line prints the pull request's Cost line. A record that
  # cannot be read prints ? and still exits 0, so cost never blocks a merge.
  t88_line() { # label path want
    local got rc=0
    got=$(bash "$t88_report" --line "$2" 2>/dev/null) || rc=$?
    if [ "$rc" -eq 0 ] && [ "$got" = "$3" ]; then ok "T88 cost line: $1"; else bad "T88 cost line: $1" "rc=$rc got: $got"; fi
  }
  t88_line "Claude Code" "$t88_fx/claude/s1.jsonl" \
    'Cost: 2 dispatches, ~2k dispatch tokens, ~10 min wall-clock, models: claude-sonnet-5-5 + gpt-6.3-astra[1m]'
  t88_line "Copilot CLI" "$t88_fx/copilot" \
    'Cost: 2 dispatches, ~2k dispatch tokens, ~3 min wall-clock, models: claude-sonnet-5.5 + gpt-6-astra'
  t88_line "unknown usage prints ? for the tokens only" "$t88_fx/claude-unknown/s1.jsonl" \
    'Cost: 3 dispatches, ~? dispatch tokens, ~10 min wall-clock, models: claude-sonnet-5-5 + gpt-6.3-astra[1m] + claude-haiku-5-5'
  t88_line "a corrupt record never blocks" "$t88_fx/claude-bad/s1.jsonl" \
    'Cost: ? dispatches, ~? dispatch tokens, ~? min wall-clock, models: ?'
  t88_line "a missing session never blocks" "$t88_fx/no-such-session" \
    'Cost: ? dispatches, ~? dispatch tokens, ~? min wall-clock, models: ?'
  # --pr puts the line in the pull request: added once, replaced later, the
  # rest of the body kept, and a failed edit only warns.
  mkdir -p "$t88_fx/bin"
  cat > "$t88_fx/bin/gh" <<'T88_GH'
#!/usr/bin/env bash
case "$1 $2 $3" in
  'pr view 7') cat "$T88_BODY" ;;
  'pr edit 7') [ ! -f "$T88_BODY.locked" ] || { echo 'HTTP 502: Bad Gateway' >&2; exit 1; }
    [ "$4 $5" = '--body-file -' ] || exit 1; cat > "$T88_BODY.new" && mv "$T88_BODY.new" "$T88_BODY" ;;
  *) exit 1 ;;
esac
T88_GH
  chmod +x "$t88_fx/bin/gh"
  case_err=""
  printf 'What it does.\n\nCost: lower by batching dispatches on CI\n\nCloses #1\n' > "$t88_fx/body"
  t88_pr() { T88_BODY="$t88_fx/body" PATH="$t88_fx/bin:$PATH" bash "$t88_report" --pr 7 "$1" >/dev/null 2>"$t88_fx/err" || case_err="$case_err exit-$?"; }
  t88_pr "$t88_fx/no-such-session"
  [ "$(cat "$t88_fx/body")" = "$(printf 'What it does.\n\nCost: lower by batching dispatches on CI\n\nCloses #1\n\nCost: ? dispatches, ~? dispatch tokens, ~? min wall-clock, models: ?')" ] || case_err="$case_err added:$(tr '\n' '/' < "$t88_fx/body")"
  t88_pr "$t88_fx/copilot"
  [ "$(cat "$t88_fx/body")" = "$(printf 'What it does.\n\nCost: lower by batching dispatches on CI\n\nCloses #1\n\nCost: 2 dispatches, ~2k dispatch tokens, ~3 min wall-clock, models: claude-sonnet-5.5 + gpt-6-astra')" ] || case_err="$case_err replaced:$(tr '\n' '/' < "$t88_fx/body")"
  touch "$t88_fx/body.locked"; t88_pr "$t88_fx/copilot"; grep -q 'HTTP 502' "$t88_fx/err" || case_err="$case_err failed-edit-silent"
  installer_result "T88 cost line: --pr adds it once, replaces it later, keeps the body, and never blocks"
else
  bad "T88 cost report" "$t88_report missing"
fi

# ---------------------------------------------------------------- T90
# Lean build skill (#105): the four sections only gated flows use (cross-family
# audit, dispatch rules, one-clue mode, cost telemetry) live in
# reference/gates-and-dispatch.md, pinned byte for byte, with links that
# resolve from reference/. Just Do It never loads them; every flow loads
# them before every dispatch, audit, or verdict, and stops if it cannot.
t90_ref=skills/fc-build-or-fix/reference/gates-and-dispatch.md
t90_bof=skills/fc-build-or-fix/SKILL.md
t90_sections='## Cross-family audit at hard gates|## Dispatch rules|## One-clue mode|## Cost telemetry'
t90_entry='For Standard or Complex, on escalation from Just Do It before the first Standard step, and before every subagent dispatch (`Agent`, or Copilot `task`), cross-family audit, or QA verdict, load [reference/gates-and-dispatch.md](reference/gates-and-dispatch.md) unless its full text is in your context now, and reload it before judging any returned verdict if it is not; if it cannot be loaded, do not dispatch or judge. Just Do It'"'"'s verification gate does not need it.'
t90_gates='Gates 2, 5 and 6, and every audit or QA verdict, use [reference/gates-and-dispatch.md](reference/gates-and-dispatch.md); load it first unless its full text is in your context now.'
t90_citer='Before every dispatch (`Agent`, or Copilot `task`) or verdict here, load [gates-and-dispatch.md](../fc-build-or-fix/reference/gates-and-dispatch.md) unless its full text is in your context now; if it cannot be loaded, do not dispatch or judge.'
t90_citers=(fc-research fc-brainstorm fc-review fc-second-opinion fc-ship fc-explain)
# The four sections as reviewed for v6.12.0 (#115, #120, #121): any edit needs a new hash.
t90_sha=af85feb71e131ed1b7d1a9ba92f0132349fcefe25a5297d1d8906098c7d63b51
t90_contract() { # root
  local r=$1 errors="" h body sha c
  [ -f "$r/$t90_ref" ] || { printf ' no-reference\n'; return; }
  [ "$(head -1 "$r/$t90_ref")" = '# Gates and dispatch' ] || errors="$errors reference-title"
  while IFS= read -r h; do
    grep -qx -- "$h" "$r/$t90_bof" && errors="$errors still-in-skill:${h#\#\# }"
    grep -qx -- "$h" "$r/$t90_ref" || errors="$errors missing-in-reference:${h#\#\# }"
  done <<< "$(printf '%s\n' "$t90_sections" | tr '|' '\n')"
  # Hash the file bytes through EOF; a command substitution would drop trailing newlines.
  sha=$(sed -n '/^## Cross-family audit at hard gates$/,$p' "$r/$t90_ref" | shasum -a 256 | cut -d' ' -f1)
  [ "$sha" = "$t90_sha" ] || errors="$errors moved-text-changed"
  head -12 "$r/$t90_bof" | grep -qF -- "$t90_entry" || errors="$errors entry-pointer"
  sed -n '/^## Hard gates$/,/^## /p' "$r/$t90_bof" | grep -qF -- "$t90_gates" || errors="$errors gate-pointer"
  for c in "${t90_citers[@]}"; do
    grep -qF -- "$t90_citer" "$r/skills/$c/SKILL.md" || errors="$errors citer:$c"
  done
  [ -f "$r/skills/fc-build-or-fix/reference/gate-provenance.md" ] && [ -f "$r/skills/fc-build-or-fix/reference/design-check.md" ] \
    && grep -qF '](gate-provenance.md)' "$r/$t90_ref" && grep -qF '](design-check.md)' "$r/$t90_ref" \
    && ! grep -qF '](reference/' "$r/$t90_ref" || errors="$errors reference-links"
  printf '%s\n' "$errors"
}
t90_err=$(t90_contract .)
if [ -z "$t90_err" ]; then
  t90_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t90_mut")
  mkdir -p "$t90_mut/skills" && cp -R skills/. "$t90_mut/skills/"
  t90_mutate() { # label file from to want
    local orig out
    orig=$(cat "$t90_mut/$2")
    printf '%s\n' "${orig/"$3"/$4}" > "$t90_mut/$2"
    out=$(t90_contract "$t90_mut")
    printf '%s\n' "$orig" > "$t90_mut/$2"
    if [ "$out" = " $5" ]; then ok "T90 mutation: $1 rejected by its own check"
    else bad "T90 mutation: $1" "got '${out:-<empty>}', want ' $5'"; fi
  }
  t90_mutate entry-removed "$t90_bof" "$t90_entry" "" entry-pointer
  t90_mutate entry-first-only "$t90_bof" "before every subagent dispatch" "before the first subagent dispatch" entry-pointer
  t90_mutate entry-no-stop "$t90_bof" "if it cannot be loaded, do not dispatch or judge. Just" "Just" entry-pointer
  t90_mutate gate-removed "$t90_bof" "$t90_gates" "" gate-pointer
  t90_mutate citer-first-only skills/fc-brainstorm/SKILL.md "Before every dispatch" "Before your first dispatch" citer:fc-brainstorm
  t90_mutate rule-reworded "$t90_ref" "Same-family review and self-critique do not satisfy a gate." "Same-family review may satisfy a gate." moved-text-changed
  t90_mutate extra-eof-newline "$t90_ref" "Light are exempt." $'Light are exempt.\n' moved-text-changed
  t90_mutate entry-no-reload "$t90_bof" ", and reload it before judging any returned verdict if it is not;" ";" entry-pointer
  t90_mutate stale-link "$t90_ref" "](gate-provenance.md)" "](reference/gate-provenance.md)" "moved-text-changed reference-links"
  t90_mutate section-back-in-skill "$t90_bof" "## Hard gates" $'## One-clue mode\n\n## Hard gates' "still-in-skill:One-clue mode"
fi
[ -z "$t90_err" ] && ok "T90 gated-track rules on demand: moved byte for byte, fail-closed pointers in the build skill and six citers" \
                   || bad "T90 lean build skill contract" "missing:$t90_err"

# ---------------------------------------------------------------- T91
# v6.11.0 lower cost (#107, #108, #109). Each clause has a removal mutation.
# The model split sits ABOVE the canonical audit text, whose hash T90 pins.
t91_rules=(
  'small-context|skills/fc-build-or-fix/reference/run-discipline.md|^## Small context$|Send output that may be long to a temp file, then print the exit status, the summary, and every failure.'
  'small-context-ranges|skills/fc-build-or-fix/reference/run-discipline.md|^## Small context$|do not reread a file already in context unless it changed'
  'search-host-default|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|send no `model` when the host documents a cheaper default for its search agent (Copilot `explore`)'
  'search-price-unknown|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|If the price order is unknown, send none.'
  'search-recheck|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|The caller rechecks at the source every claim its decision rests on.'
  'search-cap|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|the rerun counts toward the caller'"'"'s dispatch cap, and with no slot left the gap is reported.'
  'dev-plan|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|only when the approved plan names the exact files, tests, and expected results'
  'dev-risk|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|touches no security, data, migration, public API, concurrency, or prompt text'
  'dev-same-reviewer|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|The default author wrote the task, so its family joins the developer'"'"'s recorded family in the author family set'
  'dev-not-reviewer|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|Never request a developer from the family that review would use'
  'dev-back-up|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|An ambiguity, a blocked task, an edit outside the named files, a weakened test, or any CRITICAL sends the next cycle to the default author'
  'dev-resume|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|Otherwise a fix cycle resumes the same developer'
  'never-cheaper|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|Specs, plans, synthesis, panels, preview votes, and every review keep the default rules.'
  'explicit-choice|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|An explicit user choice wins, and a refusal, error, or limit follows *Dispatch rules*.'
  'search-cheapest|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|otherwise request the cheapest listed candidate able to read and cite'
  'search-rerun|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|Rerun an unusable result once at the authoring default;'
  'dev-complex-only|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|**Developers**, Complex only:'
  'dev-vendor|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|a cheaper candidate from the session vendor'"'"'s own list'
  'dev-authors-kept|skills/fc-build-or-fix/reference/gates-and-dispatch.md|^## Cheaper workers$|and every contributing model stays in the author set.'
  'small-context-jdi|skills/fc-build-or-fix/reference/run-discipline.md|^## Small context$|Where the track allows dispatches, hand broad reading to a search helper that returns findings with sources; Just Do It reads directly.'
  'research-pointer|skills/fc-research/SKILL.md|^## Phase 1|Pick each search worker'"'"'s model by *Cheaper workers* in `gates-and-dispatch.md`.'
  'explain-pointer|skills/fc-explain/SKILL.md|^## Scope and map$|Pick helper models by *Cheaper workers* in `gates-and-dispatch.md`'
  'complex-pointer|skills/fc-build-or-fix/reference/complex-track.md|^## Flow$|or the cheaper developer that [*Cheaper workers*](gates-and-dispatch.md) allows'
)
t91_contract() { # root
  local entry label path from text section errors="" f
  for entry in "${t91_rules[@]}"; do
    IFS='|' read -r label path from text <<< "$entry"
    section=$(awk -v h="$from" '$0 ~ h { on=1; next } /^## / { on=0 } on' "$1/$path" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
  done
  for f in "$1"/skills/*/SKILL.md; do
    awk 'NR>1 && /^---$/ { exit } /^effort:/ { found=1 } END { exit !found }' "$f" \
      && errors="$errors forced-effort:$(basename "$(dirname "$f")")"
  done
  printf '%s\n' "$errors"
}
t91_err=$(t91_contract .)
if [ -z "$t91_err" ]; then
  t91_mut=$(mktemp -d)
  CLEANUP_PATHS+=("$t91_mut")
  cp -R skills "$t91_mut/"
  t91_bad=""
  for t91_entry in "${t91_rules[@]}"; do
    IFS='|' read -r t91_label t91_path t91_from t91_text <<< "$t91_entry"
    t91_orig=$(cat "$t91_path")
    printf '%s\n' "${t91_orig/"$t91_text"/}" > "$t91_mut/$t91_path"
    [ "$(t91_contract "$t91_mut")" = " $t91_label" ] || t91_bad="$t91_bad $t91_label"
    cp "$t91_path" "$t91_mut/$t91_path"
  done
  awk 'NR==2 { print "effort: max" } 1' skills/fc-review/SKILL.md > "$t91_mut/skills/fc-review/SKILL.md"
  [ "$(t91_contract "$t91_mut")" = " forced-effort:fc-review" ] || t91_bad="$t91_bad forced-effort"
  [ -z "$t91_bad" ] && ok "T91 each lower-cost clause and the effort rule is rejected when mutated" \
                     || bad "T91 lower-cost mutations" "survived:$t91_bad"
fi
[ -z "$t91_err" ] && ok "T91 small context, cheaper workers with the same reviewer, session effort" \
                   || bad "T91 lower-cost contract" "missing:$t91_err"

# ---------------------------------------------------------------- T92
# v6.11.0 daily use and cloud upkeep (#110, #111): the per-repository settings
# both CLIs read, and the structure of the cloud workflows.
if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import yaml' >/dev/null 2>&1; then
  skip "T92 cloud workflow structure (PyYAML unavailable)"
elif t92_out=$(python3 - <<'PY' 2>&1
import json, pathlib, yaml
errs = []
def need(ok, msg):
    if not ok: errs.append(msg)
def load(name):
    d = yaml.safe_load(pathlib.Path(".github", name).read_text())
    return d, (d.get("on", d.get(True)) or {}), "\n".join(str(s.get("run", "")) for j in d.get("jobs", {}).values() for s in j.get("steps", []))

s = json.loads(pathlib.Path(".claude/settings.json").read_text())
need(s == {"enabledPlugins": {"feature-crew@feature-crew": True},
           "extraKnownMarketplaces": {"feature-crew": {"source": {"source": "github", "repo": "D0n9X1n/feature-crew"}}}}, "settings")

d, on, run = load("workflows/copilot-setup-steps.yml")
need(list(d["jobs"]) == ["copilot-setup-steps"], "setup-job-name")
need(d["jobs"]["copilot-setup-steps"].get("permissions") == {"contents": "read"}, "setup-permissions")
need(any(st.get("with", {}).get("fetch-depth") == 0 for st in d["jobs"]["copilot-setup-steps"]["steps"]), "setup-full-history")
need("import yaml" in run, "setup-pyyaml-verified")

d, on, run = load("workflows/health.yml")
need({"schedule", "workflow_dispatch"} <= set(on), "health-triggers")
need(d.get("permissions") == {"contents": "read"}, "health-default-permissions")
need("scripts/check-hosts.sh" in run and "claude plugin validate . --strict" in run, "health-checks")
need("@anthropic-ai/claude-code@latest" in run and "@github/copilot@latest" in run, "health-latest-clis")
need([n for n, j in d["jobs"].items() if (j.get("permissions") or {}).get("issues") == "write"] == ["report"], "health-only-report-writes-issues")
need(d.get("concurrency") == "health" and "--paginate" in run, "health-one-issue")
need("failure()" in str(d["jobs"]["report"].get("if")), "health-report-on-failure")

d, on, run = load("workflows/cut-release.yml")
need(set(on) == {"workflow_dispatch"}, "cut-trigger")
need(d["jobs"]["cut"].get("if") == "github.ref == 'refs/heads/main'", "cut-main-only")
need(d["jobs"]["cut"].get("permissions") == {"contents": "write", "actions": "write", "pull-requests": "read"}, "cut-permissions")
need("bash scripts/cut-release.sh" in run, "cut-script")

d, on, run = load("workflows/release.yml")
need("workflow_dispatch" in on and on.get("push") == {"tags": ["v*"]}, "release-triggers")
steps = d["jobs"]["release"]["steps"]
need('[ "$GITHUB_REF_TYPE" = tag ]' in str(steps[1].get("run")), "release-tag-ref-first")
publish = str(steps[-1].get("run"))
need(-1 < publish.find("scripts/check-release-tag.sh") < publish.find("gh release create"), "release-tag-recheck")

d = yaml.safe_load(pathlib.Path(".github/dependabot.yml").read_text())
need([u["package-ecosystem"] for u in d["updates"]] == ["github-actions"], "dependabot")
print(" ".join(errs))
PY
) && [ -z "$t92_out" ]; then
  ok "T92 repository settings for both CLIs; setup, health, and release workflows keep their shape"
else
  bad "T92 daily use and cloud upkeep" "issues:$(printf '%s' "${t92_out:-python-failed}" | tail -3)"
fi

# Run the release scripts against a real local remote and a stub gh: every
# refusal must leave no tag and start no release.
t92_release() ( # prints failing case names
  set -u
  unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  r="$1"; src=$PWD
  mkdir -p "$r/bin" "$r/w/scripts" "$r/w/.claude-plugin"
  cp scripts/cut-release.sh scripts/check-release-tag.sh scripts/check-release-version.sh "$r/w/scripts/"
  cat > "$r/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$*" in
  "workflow run "*) echo "$*" >> "$STUB/dispatched" ;;
  *"/releases"*)
    [ ! -e "$STUB/api-down" ] || exit 1
    # Someone merges another PR while the checks run.
    [ ! -e "$STUB/main-moves" ] || git push -q origin "$(cat "$STUB/main-moves"):refs/heads/main"
    [ ! -e "$STUB/released" ] || echo v1.2.3 ;;
  *"/pulls"*) cat "$STUB/pulls" ;;
  *"/actions/workflows/test.yml/runs"*) cat "$STUB/runs" ;;
  *) echo "stub gh: unexpected $*" >&2; exit 9 ;;
esac
GH
  chmod +x "$r/bin/gh"
  export PATH="$r/bin:$PATH" STUB="$r" GITHUB_REPOSITORY=o/r
  git init -q --bare "$r/origin.git"
  cd "$r/w" && git init -q -b main . && git remote add origin "$r/origin.git"
  echo '{"version":"1.2.3"}' > .claude-plugin/plugin.json
  git add . && git commit -qm one && git push -q origin main
  old=$(git rev-parse HEAD); git commit -q --allow-empty -m two && git push -q origin main
  GITHUB_SHA=$(git rev-parse HEAD); export GITHUB_SHA
  good() {
    rm -f "$r/dispatched" "$r/released" "$r/api-down" "$r/main-moves"
    git push -q origin :refs/tags/v1.2.3 2>/dev/null; git tag -d v1.2.3 >/dev/null 2>&1
    echo '[{"merged_at":"2026-01-01T00:00:00Z","merge_commit_sha":"'"$GITHUB_SHA"'","base":{"ref":"main"}}]' > "$r/pulls"
    echo '{"workflow_runs":[{"event":"push","head_branch":"main","head_sha":"'"$GITHUB_SHA"'","conclusion":"success"}]}' > "$r/runs"
  }
  tag_at() { git ls-remote origin refs/tags/v1.2.3 | cut -f1; }
  refuses() { # label
    bash scripts/cut-release.sh >"$r/log" 2>&1 && echo "$1:accepted"
    [ ! -e "$r/dispatched" ] || echo "$1:dispatched"
  }
  good; bash scripts/cut-release.sh >"$r/log" 2>&1 || echo "good:$(tail -1 "$r/log")"
  [ "$(tag_at)" = "$GITHUB_SHA" ] || echo good:no-tag
  grep -q -- '--ref v1.2.3' "$r/dispatched" 2>/dev/null || echo good:no-dispatch
  rm -f "$r/dispatched"; bash scripts/cut-release.sh >"$r/log" 2>&1 || echo "resume:refused"
  [ -e "$r/dispatched" ] || echo resume:no-dispatch
  touch "$r/released"; rm -f "$r/dispatched"; refuses already-released
  good; touch "$r/api-down"; refuses release-lookup-fails
  good; next=$(git commit-tree -p HEAD -m three 'HEAD^{tree}'); echo "$next" > "$r/main-moves"
  refuses main-moves-during-checks; [ -z "$(tag_at)" ] || echo main-moves:tagged
  git push -q -f origin "$GITHUB_SHA:refs/heads/main"
  good; echo '[]' > "$r/pulls"; refuses direct-push; [ -z "$(tag_at)" ] || echo direct-push:tagged
  good; sed -i.bak "s/$GITHUB_SHA/$old/" "$r/pulls"; refuses other-merge-commit
  good; sed -i.bak 's/success/failure/' "$r/runs"; refuses red-tests
  good; sed -i.bak 's/"push"/"pull_request"/' "$r/runs"; refuses pr-run-only
  good; git push -q origin "$old:refs/tags/v1.2.3"; refuses tag-elsewhere
  good; new=$GITHUB_SHA; GITHUB_SHA=$old; good; refuses stale-main; GITHUB_SHA=$new
  good; git push -q origin "$GITHUB_SHA:refs/tags/v1.2.3"
  bash scripts/check-release-tag.sh v1.2.3 "$GITHUB_SHA" >/dev/null 2>&1 || echo tag-check:lightweight
  git push -q -f origin "$old:refs/tags/v1.2.3"
  bash scripts/check-release-tag.sh v1.2.3 "$GITHUB_SHA" >/dev/null 2>&1 && echo tag-check:moved-accepted
  git tag -a -m x -f v1.2.3 "$GITHUB_SHA" >/dev/null && git push -q -f origin refs/tags/v1.2.3
  bash scripts/check-release-tag.sh v1.2.3 "$GITHUB_SHA" >/dev/null 2>&1 || echo tag-check:annotated
  git push -q origin :refs/tags/v1.2.3; git push -q origin "$GITHUB_SHA:refs/heads/v1.2.3"
  bash scripts/check-release-tag.sh v1.2.3 "$GITHUB_SHA" >/dev/null 2>&1 && echo tag-check:branch-accepted
  cd "$src" || exit 1
)
# check-hosts.sh must fail when a CLI reports success but installs nothing
# usable, even with a full marketplace clone in the same home.
t92_hosts() ( # root, mode -> exit status of check-hosts.sh
  mkdir -p "$1/bin"
  cat > "$1/bin/claude" <<'STUB'
#!/usr/bin/env bash
cli=$(basename "$0"); dest="$HOME/.copilot/installed-plugins/feature-crew/feature-crew"
case "$*" in
  "plugin marketplace list") echo feature-crew ;;
  "plugin marketplace add "*) mkdir -p "$HOME/marketplaces/feature-crew" && cp -R "$FC_SRC/skills" "$FC_SRC/scripts" "$HOME/marketplaces/feature-crew/" ;;
  "plugin install "*) mkdir -p "$dest"; [ "$FC_MODE" = empty ] || cp -R "$FC_SRC/skills" "$dest/"
    [ "$FC_MODE" = empty ] || [ "$FC_MODE" = no-scripts ] || cp -R "$FC_SRC/scripts" "$dest/" ;;
  "plugin list --json")
    on=true; [ "$FC_MODE" != disabled ] || on=false
    if [ "$cli" = claude ]; then echo '[{"id":"feature-crew@feature-crew","enabled":'$on',"installPath":"'"$dest"'"}]'
    else echo '[{"name":"feature-crew","marketplace":"feature-crew","enabled":'$on'}]'; fi ;;
esac
STUB
  chmod +x "$1/bin/claude" && cp "$1/bin/claude" "$1/bin/copilot"
  FC_SRC=$PWD FC_MODE=$2 PATH="$1/bin:$PATH" bash scripts/check-hosts.sh > "$1/log" 2>&1
)
t92_tmp=$(mktemp -d)
CLEANUP_PATHS+=("$t92_tmp")
case_err=""
t92_hosts "$t92_tmp" good || case_err="$case_err good:$(grep -A1 FAIL "$t92_tmp/log" | head -2 | tr '\n' ' ')"
for t92_mode in empty disabled; do
  t92_hosts "$t92_tmp" "$t92_mode" && case_err="$case_err $t92_mode-accepted"
  [ "$(grep -c '^FAIL' "$t92_tmp/log")" = 6 ] || case_err="$case_err $t92_mode-not-6-failures"
done
t92_hosts "$t92_tmp" no-scripts && case_err="$case_err no-scripts-accepted"
[ "$(grep -c "^FAIL .* the skills' scripts run from the install" "$t92_tmp/log")" = 2 ] || case_err="$case_err no-scripts-not-2-failures"
installer_result "T92 host check fails when either CLI's install, user-wide or per repository, is empty or disabled, or lacks the skills' scripts"
t92_tmp=$(mktemp -d)
CLEANUP_PATHS+=("$t92_tmp")
t92_err=$(t92_release "$t92_tmp" 2>&1 | tr '\n' ' ')
[ -z "$t92_err" ] && ok "T92 cut-release tags only a merged, green main head; a moved tag or same-named branch cannot publish" \
                   || bad "T92 release scripts" "issues: $t92_err"

# ---------------------------------------------------------------- T93
# The CI watcher (#125, #127): scripts/ci-watch.sh waits for every expected
# workflow on one exact head, reruns only jobs that never got a runner, and
# names each outcome. It runs against a gh stand-in whose clock moves only when
# the watcher sleeps, so eight hours of retries take seconds here.
t93_watch=scripts/ci-watch.sh; t93_repo=$PWD
t93_root=$(mktemp -d)
CLEANUP_PATHS+=("$t93_root")
mkdir -p "$t93_root/bin"
for t93_cmd in gh date sleep; do cp tests/stub-gh "$t93_root/bin/$t93_cmd" 2>/dev/null && chmod +x "$t93_root/bin/$t93_cmd"; done
t93_ci='.github/workflows/ci.yml'; t93_wiki='.github/workflows/wiki.yml'
t93_case() { # name, runs, jobs; PR #7 is open on one head with base main
  t93_dir="$t93_root/$1"; mkdir -p "$t93_dir"
  printf '%s\n' "$2" > "$t93_dir/runs"; printf '%s\n' "$3" > "$t93_dir/jobs"
  printf 'ci.yml\nwiki.yml\n' > "$t93_dir/workflows"
  echo 'OPEN|aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa|main' > "$t93_dir/pr"; : > "$t93_dir/calls"; : > "$t93_dir/reruns"
}
t93_done() { installer_result "$1"; case_err=""; } # one result may cover several cases, so only this clears the errors
case_err=""
t93_go() { # outcome wanted, watcher arguments
  local want=$1 rc=0; shift
  t93_out=$(FC_CASE="$t93_dir" PATH="$t93_root/bin:$PATH" bash "$t93_watch" "$@" 2> "$t93_dir/err") || rc=$?
  [ "$(printf '%s\n' "$t93_out" | head -1)" = "outcome: $want" ] || case_err="$case_err outcome:'$(printf '%s' "$t93_out" | head -3 | tr '\n' ' ')'(want-$want)"
  if [ "$want" = passed ]; then [ "$rc" = 0 ] || case_err="$case_err exit-$rc"; else [ "$rc" != 0 ] || case_err="$case_err exit-0-for-$want"; fi
}
t93_has() { case "$t93_out" in *"$1"*) ;; *) case_err="$case_err missing:'$1'" ;; esac; }
t93_reruns() { [ "$(wc -l < "$t93_dir/reruns" | tr -d ' ')" = "$1" ] || case_err="$case_err reruns:$(wc -l < "$t93_dir/reruns" | tr -d ' ')(want-$1)"; }
t93_pr=(--pr 7 --head aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
if [ ! -f "$t93_watch" ]; then
  bad "T93 CI watcher" "$t93_watch missing"
elif ! command -v jq >/dev/null 2>&1; then
  skip "T93 CI watcher (jq unavailable for the gh stand-in)"
else
  t93_case success "11|$t93_ci|pull_request|feature|0|3|1000000" $'11|build|success\n11|test|success'
  t93_go passed "${t93_pr[@]}" --expect ci.yml; t93_has 'build | success'; t93_has 'test | success'; t93_reruns 0
  t93_done "T93 a green run on the exact head passes and names each job"

  t93_case failure "11|$t93_ci|pull_request|feature|0|50|1000000" $'11|build|failure!\n11|slow|success'
  t93_go failed "${t93_pr[@]}" --expect ci.yml; t93_has 'build | failure'; t93_has 'https://github.com/o/r/actions/job/111'; t93_reruns 0
  [ "$(cat "$t93_dir/tick" 2>/dev/null || echo 0)" -lt 3 ] || case_err="$case_err waited-past-the-failure"
  t93_done "T93 a real failure is reported at once, while other jobs still run"

  t93_case lost "11|$t93_ci|pull_request|feature|0|2|1000000" $'11|mac|lost,lost,success\n11|publish|skipped,skipped,success\n11|linux|success'
  t93_go passed "${t93_pr[@]}" --expect ci.yml; t93_reruns 2; t93_has 'mac | success'
  t93_done "T93 a lost runner with a skipped dependent job is rerun until it passes"

  t93_case lost-and-real "11|$t93_ci|pull_request|feature|0|2|1000000"$'\n'"12|$t93_wiki|pull_request|feature|0|1|1000000" $'11|mac|lost\n12|docs|failure'
  t93_go failed "${t93_pr[@]}" --expect ci.yml --expect wiki.yml; t93_reruns 0; t93_has 'docs | failure'
  t93_done "T93 a real failure next to a lost runner is reported, not retried"

  t93_case same-run "11|$t93_ci|pull_request|feature|0|2|1000000" $'11|mac|lost\n11|windows|cancelled'
  t93_go cancelled "${t93_pr[@]}" --expect ci.yml; t93_reruns 0; t93_has 'windows | cancelled'
  t93_done "T93 an ordinary cancellation is neither a pass nor a lost runner"

  t93_case lost-and-optional "11|$t93_ci|pull_request|feature|0|2|1000000" $'11|mac|lost\n11|lint|failure'
  echo mac > "$t93_dir/required"
  t93_go cancelled "${t93_pr[@]}" --expect ci.yml; t93_reruns 0; t93_has 'lint | failure'
  t93_done "T93 a lost runner beside an optional failure is reported at once, not waited on"

  t93_case refused "11|$t93_ci|pull_request|feature|0|1|1000000" '11|mac|lost'
  echo 'HTTP 403: Must have admin rights to Repository. (https://api.github.com/)' > "$t93_dir/rerun-error"
  t93_go retry-limit "${t93_pr[@]}" --expect ci.yml; t93_has 'HTTP 403'; t93_reruns 0
  [ "$(cat "$t93_dir/tick")" -lt 10 ] || case_err="$case_err waited-on-a-refused-rerun"
  t93_done "T93 a rerun that GitHub refuses is reported with its reason"

  t93_case limit "11|$t93_ci|pull_request|feature|0|1|1000000" '11|mac|lost'
  t93_go retry-limit "${t93_pr[@]}" --expect ci.yml --interval 1800; t93_has 'gh run rerun 11 --failed'; t93_has 'self-hosted'
  t93_hours=$(( ($(cat "$t93_dir/clock") - 1000000) / 3600 ))
  [ "$t93_hours" = 8 ] || case_err="$case_err stopped-after-${t93_hours}h(want-8)"
  [ "$(wc -l < "$t93_dir/reruns")" -gt 5 ] || case_err="$case_err too-few-reruns"
  t93_done "T93 lost runners are retried for eight hours, then the report gives the command that continues"

  t93_case github-cap "11|$t93_ci|pull_request|feature|0|1|1000000" '11|mac|lost'
  echo 51 > "$t93_dir/attempt.11"
  t93_go retry-limit "${t93_pr[@]}" --expect ci.yml; t93_reruns 0; t93_has '50 reruns'
  t93_done "T93 GitHub's cap of 50 reruns stops the retries early"

  t93_case network "11|$t93_ci|pull_request|feature|0|2|1000000" '11|build|success'
  echo 25 > "$t93_dir/errors"
  t93_go passed "${t93_pr[@]}" --expect ci.yml
  t93_done "T93 network and API errors are waited out, never read as a verdict"

  t93_case auth "11|$t93_ci|pull_request|feature|0|2|1000000" '11|build|success'
  echo 9999 > "$t93_dir/errors"; echo 'HTTP 401: Bad credentials (https://api.github.com/)' > "$t93_dir/error-text"
  t93_go api-error "${t93_pr[@]}" --expect ci.yml; t93_has 'HTTP 401'
  t93_done "T93 an error that waiting cannot fix is reported"

  t93_case not-started '' ''
  t93_go not-started "${t93_pr[@]}" --expect ci.yml; t93_has 'ci.yml'; t93_has 'Actions tab'
  t93_done "T93 CI that never starts is its own outcome and names the Actions tab"

  t93_case partly "12|$t93_wiki|pull_request|feature|0|1|1000000" '12|docs|success'
  t93_go not-started "${t93_pr[@]}" --expect ci.yml --expect wiki.yml; t93_has 'ci.yml'
  t93_done "T93 one fast green workflow does not pass for a main workflow that has not registered"

  t93_case partly-busy "12|$t93_wiki|pull_request|feature|0|100|1000000" '12|docs|success'
  t93_go not-started "${t93_pr[@]}" --expect ci.yml --expect wiki.yml
  [ "$(cat "$t93_dir/tick")" -lt 20 ] || case_err="$case_err waited-for-the-other-workflow"
  t93_done "T93 a workflow that never registers is reported in minutes, even while another one runs"

  t93_case late "12|$t93_wiki|pull_request|feature|0|1|1000000"$'\n'"11|$t93_ci|pull_request|feature|3|3|1000000" $'12|docs|success\n11|build|success'
  t93_go passed "${t93_pr[@]}" --expect ci.yml --expect wiki.yml; t93_has 'build | success'
  t93_done "T93 a workflow that registers late is waited for"

  t93_case queued "11|$t93_ci|pull_request|feature|0|14|1000000" '11|build|success'
  t93_go passed "${t93_pr[@]}" --expect ci.yml
  t93_done "T93 queued CI is waited for, not called unstarted"

  t93_case no-ci '' ''; rm "$t93_dir/workflows"
  t93_go no-ci "${t93_pr[@]}" --expect none
  t93_done "T93 a repository without CI is told apart from CI that did not start"

  t93_case none-expected '' ''
  t93_go none-expected "${t93_pr[@]}" --expect none; t93_has 'ci.yml'
  t93_done "T93 a change that triggers no workflow lists the workflows for a second look"

  t93_case required-missing "12|$t93_wiki|pull_request|feature|0|1|1000000" '12|docs|success'
  echo framework > "$t93_dir/required"
  t93_go not-started "${t93_pr[@]}" --expect wiki.yml; t93_has 'framework'
  t93_done "T93 a required check that never appears blocks even when nobody expected its workflow"

  t93_case optional "11|$t93_ci|pull_request|feature|0|2|1000000" $'11|framework|success\n11|lint|failure'
  echo framework > "$t93_dir/required"
  t93_go passed "${t93_pr[@]}" --expect ci.yml; t93_has 'lint | failure'
  t93_done "T93 a failing optional check is named but does not fail the required ones"

  t93_case optional-lost "11|$t93_ci|pull_request|feature|0|1|1000000" $'11|build|success\n11|lint|lost'
  echo build > "$t93_dir/required"
  t93_go passed "${t93_pr[@]}" --expect ci.yml; t93_reruns 0; t93_has 'lint | lost runner'
  t93_done "T93 an optional check without a runner is named, not retried"

  t93_case allowed-beside-lost "11|$t93_ci|pull_request|feature|0|1|1000000" $'11|mac|lost\n11|nightly-os|failure'
  echo success > "$t93_dir/conclusion.11"
  t93_go cancelled "${t93_pr[@]}" --expect ci.yml; t93_reruns 0
  t93_done "T93 a lost runner beside a failure that the workflow allows is not rerun"

  t93_case allowed "11|$t93_ci|pull_request|feature|0|2|1000000" $'11|build|success\n11|nightly-os|failure'
  echo success > "$t93_dir/conclusion.11"
  t93_go passed "${t93_pr[@]}" --expect ci.yml; t93_has 'nightly-os | failure, allowed'
  t93_case allowed-required "11|$t93_ci|pull_request|feature|0|2|1000000" $'11|build|success\n11|nightly-os|failure'
  echo success > "$t93_dir/conclusion.11"; echo nightly-os > "$t93_dir/required"
  t93_go failed "${t93_pr[@]}" --expect ci.yml
  t93_done "T93 a failure the workflow allows is named and passes, unless that check is required"

  t93_case skipped-required "11|$t93_ci|pull_request|feature|0|2|1000000" $'11|framework|skipped\n11|lint|success'
  echo framework > "$t93_dir/required"
  t93_go skipped "${t93_pr[@]}" --expect ci.yml; t93_has 'framework | skipped'
  t93_done "T93 a skipped required check is never a pass"

  t93_case external "11|$t93_ci|pull_request|feature|0|2|1000000" '11|build|success'
  echo 'buildkite|completed|failure' > "$t93_dir/external"
  t93_go failed "${t93_pr[@]}" --expect ci.yml; t93_has 'buildkite | failure'
  t93_done "T93 a check from another CI service counts"

  t93_case moved "11|$t93_ci|pull_request|feature|0|9|1000000" '11|build|success'
  echo '2|dddddddddddddddddddddddddddddddddddddddd' > "$t93_dir/head-moves"
  t93_go head-changed "${t93_pr[@]}" --expect ci.yml; t93_has 'dddddddddddddddddddddddddddddddddddddddd'
  t93_done "T93 a new head stops the watch"

  t93_case merged "11|$t93_ci|pull_request|feature|0|9|1000000" '11|build|success'
  echo 'MERGED|aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa|main' > "$t93_dir/pr"
  t93_go pr-merged "${t93_pr[@]}" --expect ci.yml
  t93_done "T93 a merged or closed PR stops the watch"

  t93_case wrong-trigger "11|$t93_ci|workflow_dispatch|feature|0|1|1000000"$'\n'"12|$t93_wiki|pull_request|feature|0|1|1000000" $'11|build|success\n12|docs|success'
  t93_go not-started "${t93_pr[@]}" --expect ci.yml --expect wiki.yml; t93_has 'ci.yml'; t93_has 'workflow_dispatch'
  t93_done "T93 a manual run of the same commit never stands in for the workflow the PR should have started"

  t93_case push-trigger "11|$t93_ci|push|feature|0|1|1000000" '11|build|success'
  t93_go not-started "${t93_pr[@]}" --expect ci.yml; t93_has 'ci.yml:push'
  t93_case push-named "11|$t93_ci|push|feature|0|1|1000000" '11|build|success'
  t93_go passed "${t93_pr[@]}" --expect ci.yml:push
  t93_done "T93 a workflow that only runs on push is expected by naming that trigger"

  t93_case target "11|$t93_ci|pull_request_target|feature|0|1|1000000" '11|label|success'
  t93_go not-started "${t93_pr[@]}" --expect ci.yml; t93_has 'ci.yml:pull_request_target'
  t93_done "T93 a run in the base branch's context does not prove the head"

  t93_case other-pr "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
  echo 8 > "$t93_dir/prs.11"
  t93_go not-started "${t93_pr[@]}" --expect ci.yml
  t93_done "T93 another PR's run of the same commit does not count"

  t93_case other-branch "11|$t93_ci|pull_request|unrelated|0|1|1000000" '11|build|success'
  t93_go not-started "${t93_pr[@]}" --expect ci.yml
  t93_case other-branch-lost "11|$t93_ci|pull_request|unrelated|0|1|1000000" '11|build|lost'
  t93_go not-started "${t93_pr[@]}" --expect ci.yml; t93_reruns 0
  t93_case other-fork "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
  echo 'someone/r' > "$t93_dir/repo.11"
  t93_go not-started "${t93_pr[@]}" --expect ci.yml
  t93_case other-trigger "11|$t93_ci|workflow_run|unrelated|0|1|1000000" '11|build|success'
  echo 8 > "$t93_dir/prs.11"
  t93_go not-started "${t93_pr[@]}" --expect ci.yml:workflow_run
  t93_case other-trigger-lost "11|$t93_ci|pull_request|feature|0|1|1000000"$'\n'"12|$t93_wiki|workflow_run|unrelated|0|1|1000000" $'11|build|success\n12|docs|lost'
  t93_go passed "${t93_pr[@]}" --expect ci.yml; t93_reruns 0
  t93_done "T93 a run that names no PR counts only from the PR's own branch and repository"

  t93_case spaced "11|.github/workflows/not ci.yml|pull_request|feature|0|1|1000000" '11|build|success'
  t93_go not-started "${t93_pr[@]}" --expect ci.yml
  t93_case spaced-named "11|.github/workflows/main ci.yml|pull_request|feature|0|1|1000000" '11|build|success'
  t93_go passed "${t93_pr[@]}" --expect 'main ci.yml'
  t93_done "T93 workflow names are matched whole, spaces included"

  t93_case app "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
  echo 'deploy|completed|success' > "$t93_dir/external"; printf 'deploy|555\nbuild|15368\n' > "$t93_dir/required"
  t93_go not-started "${t93_pr[@]}" --expect ci.yml; t93_has 'required check deploy'
  t93_case app-right "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
  echo 'deploy|completed|success' > "$t93_dir/external"; printf 'deploy|222\nbuild|15368\n' > "$t93_dir/required"
  t93_go passed "${t93_pr[@]}" --expect ci.yml
  for t93_who in 'circleci[bot]|passed' 'someone|not-started'; do
    t93_case "status-${t93_who%%|*}" "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
    printf 'deploy|success|%s\ndeploy|failure|%s\n' "${t93_who%%|*}" "${t93_who%%|*}" > "$t93_dir/statuses"; echo 'deploy|555' > "$t93_dir/required"
    t93_go "${t93_who##*|}" "${t93_pr[@]}" --expect ci.yml
  done
  for t93_new in 'failure|failed' 'success|passed'; do # status names ignore case; only the newest counts
    t93_old=success; [ "${t93_new%%|*}" = failure ] || t93_old=failure
    for t93_rule in deploy ''; do
      t93_case "status-case-$t93_old-$t93_rule" "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
      printf 'Deploy|%s|circleci[bot]\ndeploy|%s|circleci[bot]\n' "${t93_new%%|*}" "$t93_old" > "$t93_dir/statuses"
      [ -z "$t93_rule" ] || echo 'deploy|555' > "$t93_dir/required"
      t93_go "${t93_new##*|}" "${t93_pr[@]}" --expect ci.yml
    done
  done
  t93_case status-unbound "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
  printf 'deploy|success|someone\ninternal|success|private[bot]\n' > "$t93_dir/statuses"; echo deploy > "$t93_dir/required"
  t93_go passed "${t93_pr[@]}" --expect ci.yml
  t93_done "T93 a required check counts only from the app that the rule names"

  t93_case retargeted "11|$t93_ci|pull_request|feature|0|4|1000000" '11|build|success'
  echo '2|stable' > "$t93_dir/base-moves"; echo extra > "$t93_dir/required.stable"
  t93_go not-started "${t93_pr[@]}" --expect ci.yml; t93_has 'required check extra'
  t93_done "T93 a PR that moves to another base is held to that base's required checks"

  t93_case main-skipped "11|$t93_ci|pull_request|feature|0|1|1000000"$'\n'"12|$t93_wiki|pull_request|feature|0|1|1000000" $'11|build|skipped\n12|docs|success'
  t93_go skipped "${t93_pr[@]}" --expect ci.yml --expect wiki.yml; t93_has 'ci.yml'
  t93_case main-empty "11|$t93_ci|pull_request|feature|0|1|1000000"$'\n'"12|$t93_wiki|pull_request|feature|0|1|1000000" '12|docs|success'
  t93_go skipped "${t93_pr[@]}" --expect ci.yml --expect wiki.yml; t93_has 'ci.yml'
  t93_case main-cancelled "11|$t93_ci|pull_request|feature|0|1|1000000"$'\n'"12|$t93_wiki|pull_request|feature|0|1|1000000" $'11|build|cancelled\n12|docs|success'
  echo docs > "$t93_dir/required"
  t93_go cancelled "${t93_pr[@]}" --expect ci.yml --expect wiki.yml
  t93_done "T93 a green workflow never hides a skipped, empty, or cancelled main one, even when only the green one is required"

  t93_case rules-unknown "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
  echo 'HTTP 403: Resource not accessible by personal access token (https://api.github.com/)' > "$t93_dir/rules-error"
  t93_go api-error "${t93_pr[@]}" --expect ci.yml; t93_has 'required checks'
  t93_case rules-unavailable "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|success'
  echo 'HTTP 403: Upgrade to GitHub Pro or make this repository public to enable this feature. (https://api.github.com/)' > "$t93_dir/rules-error"
  t93_go passed "${t93_pr[@]}" --expect ci.yml
  t93_done "T93 required checks that cannot be read are never treated as none; a plan without branch rules has none"

  t93_case closed "11|$t93_ci|pull_request|feature|0|9|1000000" '11|build|success'
  echo 'CLOSED|aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa|main' > "$t93_dir/pr"
  t93_go pr-closed "${t93_pr[@]}" --expect ci.yml
  t93_case endless "11|$t93_ci|pull_request|feature|0|3000|1000000" '11|build|success'
  t93_go timed-out "${t93_pr[@]}" --expect ci.yml --interval 3600 --retry-hours 1; t93_has 'ci.yml'
  t93_done "T93 a closed PR and a run that never ends stop the watch"

  t93_case approval "11|$t93_ci|pull_request|feature|0|1|1000000" '11|build|skipped'
  echo action_required > "$t93_dir/conclusion.11"
  t93_go action-required "${t93_pr[@]}" --expect ci.yml
  t93_done "T93 a run that waits for a person is reported"

  t93_case release "11|$t93_ci|push|main|0|1|1000000"$'\n'"13|.github/workflows/release.yml|push|v1.2.3|1|2|1000000" $'11|build|failure\n13|publish|lost,success'
  t93_go passed --ref v1.2.3 --head aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --expect release.yml; t93_reruns 1
  t93_done "T93 a release run is watched by its tag, apart from other runs of the same commit"

  for t93_end in cancelled failure; do
    t93_case "release-$t93_end" "13|.github/workflows/release.yml|push|v1.2.3|0|2|1000000" $'13|test|success\n13|publish|skipped'
    echo "$t93_end" > "$t93_dir/conclusion.13"
    t93_want=cancelled; [ "$t93_end" = cancelled ] || t93_want=failed
    t93_go "$t93_want" --ref v1.2.3 --head aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --expect release.yml
  done
  t93_done "T93 a release run that ended cancelled or failed never passes on one green job"

  t93_case usage '' ''
  for t93_args in '--pr 7 --head aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' '--head aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --expect ci.yml' '--pr 7 --expect ci.yml' '--pr 7 --head aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --expect ci.yml --bogus' '--pr 7 --head abc1234 --expect ci.yml'; do
    t93_rc=0; FC_CASE="$t93_dir" PATH="$t93_root/bin:$PATH" bash "$t93_watch" $t93_args >/dev/null 2>&1 || t93_rc=$?
    [ "$t93_rc" = 2 ] || case_err="$case_err '$t93_args':exit-$t93_rc(want-2)"
  done
  [ ! -s "$t93_dir/calls" ] || case_err="$case_err called-gh-before-checking-arguments"
  t93_done "T93 the watcher refuses to run without a head, a target, and the expected workflows"

  t93_preflight() { # name, cron, last scheduled run, epoch now
    t93_case "$1" '' ''; echo "$2" > "$t93_dir/cron"; echo "$4" > "$t93_dir/clock"
    [ -z "$3" ] || echo "$3" > "$t93_dir/last-scheduled"
    mkdir -p "$t93_dir/repo/.github/workflows"; : > "$t93_dir/repo/.github/workflows/ci.yml"; : > "$t93_dir/repo/.github/workflows/fresh.yml"
    t93_out=$(cd "$t93_dir/repo" && FC_CASE="$t93_dir" PATH="$t93_root/bin:$PATH" bash "$t93_repo/$t93_watch" --preflight 2>&1) || case_err="$case_err exit-$?"
  }
  t93_day=86400
  t93_preflight paused '17 6 * * *' 1970-01-05T06:17:00Z $((20 * t93_day))
  t93_has 'workflow: .github/workflows/ci.yml | active | 1970-01-10T00:00:00Z'
  t93_has 'warn: .github/workflows/nightly.yml is scheduled'; t93_has 'Actions tab'
  t93_has 'warn: .github/workflows/old.yml is disabled_fork'
  t93_has 'warn: .github/workflows/fresh.yml is in this checkout but GitHub does not list it'
  case "$t93_out" in *'warn: .github/workflows/ci.yml'*) case_err="$case_err healthy-workflow-warned" ;; esac
  t93_done "T93 preflight warns about a disabled workflow and a schedule that stopped, and names the Actions tab"
  t93_preflight on-time '17 6 * * 1' 1970-01-05T06:17:00Z $((14 * t93_day))
  case "$t93_out" in *'warn: .github/workflows/nightly.yml'*) case_err="$case_err weekly-schedule-called-overdue" ;; esac
  t93_preflight never '17 6 1 * *' '' $((90 * t93_day)); t93_has 'warn: .github/workflows/nightly.yml is scheduled'
  t93_preflight hourly '5 * * * *' '' $((2 * t93_day)); t93_has 'warn: .github/workflows/nightly.yml is scheduled'
  t93_preflight quarter '*/15 * * * *' '' $((25 * 3600)); t93_has 'warn: .github/workflows/nightly.yml is scheduled'
  t93_preflight quarters '0,15,30,45 * * * *' '' $((25 * 3600)); t93_has 'warn: .github/workflows/nightly.yml is scheduled'
  t93_preflight twice '0 0,12 * * *' '' $((55 * 3600)); t93_has 'warn: .github/workflows/nightly.yml is scheduled'
  t93_preflight twice-ok '0 0,12 * * *' '' $((40 * 3600))
  case "$t93_out" in *'warn: .github/workflows/nightly.yml'*) case_err="$case_err twice-a-day-called-overdue-early" ;; esac
  t93_preflight several $'17 6 1 * *\n5 */6 * * *' 1970-01-05T06:17:00Z $((8 * t93_day)); t93_has 'warn: .github/workflows/nightly.yml is scheduled'
  t93_done "T93 preflight measures a schedule by its shortest period and counts one that never ran"
  t93_preflight unreadable '17 6 * * *' '' 0; touch "$t93_dir/no-source"
  t93_out=$(cd "$t93_dir/repo" && FC_CASE="$t93_dir" PATH="$t93_root/bin:$PATH" bash "$t93_repo/$t93_watch" --preflight 2>&1)
  t93_has 'warn: .github/workflows/nightly.yml could not be read'
  t93_done "T93 preflight says when it could not read a workflow's schedule"
fi

# ---------------------------------------------------------------- T94
# A review's record check (#121) is a script, not a query rebuilt by hand:
# scripts/verify-review.sh prints the models and families that answered and any
# forbidden call, and passes only a finished review from outside the author's
# families. Both record formats; everything unknown fails closed.
t94_v=scripts/verify-review.sh
t94_fx=$(mktemp -d)
CLEANUP_PATHS+=("$t94_fx")
t94_a() { # file, model, content JSON, stop reason
  local block=${3-}
  [ -n "$block" ] || block='{"type":"text","text":"PASS"}'
  printf '{"type":"assistant","message":{"id":"m1","model":%s,"stop_reason":"%s","content":[%s]}}\n' "$2" "${4:-end_turn}" "$block" >> "$t94_fx/$1"
}
t94_e() { printf '%s\n' "$2" >> "$t94_fx/$1"; }
t94_read='{"type":"tool_use","id":"t1","name":"Read","input":{}}'
t94_a valid.jsonl '"gpt-6.3-astra[1m]"' "$t94_read" tool_use; t94_a valid.jsonl '"gpt-6.3-astra[1m]"'
t94_a same.jsonl '"claude-opus-5-5"'
t94_a prefix.jsonl '"anthropic/claude"'
t94_a switch.jsonl '"gpt-6.3-astra"' "$t94_read" tool_use; t94_a switch.jsonl '"us.anthropic.claude-opus-5-5"'
mkdir -p "$t94_fx/s/subagents"
t94_a s/subagents/agent-r.jsonl '"gpt-6.3-astra"' '{"type":"tool_use","id":"call-7","name":"Agent","input":{}}' tool_use; t94_a s/subagents/agent-r.jsonl '"gpt-6.3-astra"'
t94_e s/subagents/agent-k.meta.json '{"toolUseId":"call-7","agentType":"Explore"}'; t94_a s/subagents/agent-k.jsonl '"gemini-4-neon"'
t94_a stream.jsonl '"gpt-6.3-astra"'; t94_e stream.jsonl '{"type":"stream_event","event":{"content_block":{"type":"tool_use","id":"x","name":"Skill"}}}'
t94_a streammodel.jsonl '"gpt-6.3-astra"'; t94_e streammodel.jsonl '{"type":"stream_event","event":{"message":{"model":"claude-opus-5-5"}}}'
t94_e nomodel.jsonl '{"type":"assistant","message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
t94_a synthetic.jsonl '"gpt-6.3-astra"'; t94_a synthetic.jsonl '"<synthetic>"'
t94_a cut.jsonl '"gpt-6.3-astra"'; printf '{"type":"assistant","mess' >> "$t94_fx/cut.jsonl"
t94_a unfinished.jsonl '"gpt-6.3-astra"' "$t94_read" tool_use
: > "$t94_fx/empty.jsonl"
t94_cop() { # directory: a finished review dispatched as call_R beside another dispatch
  mkdir -p "$t94_fx/$1"
  t94_e "$1/events.jsonl" '{"type":"tool.execution_start","data":{"toolCallId":"call_R","toolName":"task"}}'
  t94_e "$1/events.jsonl" '{"type":"subagent.started","data":{"toolCallId":"call_R","model":"gpt-6-astra"}}'
  t94_e "$1/events.jsonl" '{"type":"assistant.message","data":{"parentToolCallId":"call_R","model":"gpt-6-astra"}}'
  t94_e "$1/events.jsonl" '{"type":"assistant.message","data":{"model":"claude-opus-5.5"}}'
  t94_e "$1/events.jsonl" '{"type":"tool.execution_start","data":{"toolCallId":"call_X","toolName":"task","parentToolCallId":"call_OTHER"}}'
  [ "${2-}" = unfinished ] || t94_e "$1/events.jsonl" '{"type":"subagent.completed","data":{"toolCallId":"call_R","model":"gpt-6-astra"}}'
}
for t94_d in cop cop-call cop-unknown cop-same cop-cut cop-resumed cop-closed cop-nameless; do t94_cop $t94_d; done
for t94_d in cop-unfinished cop-switch cop-placeholder; do t94_cop $t94_d unfinished; done
printf '{"type":"assistant.message","da' >> "$t94_fx/cop-cut/events.jsonl"
t94_e cop-resumed/events.jsonl '{"type":"subagent.started","data":{"toolCallId":"call_R","model":"gpt-6-astra"}}'
t94_e cop-closed/events.jsonl '{"type":"tool.execution_complete","data":{"toolCallId":"call_R","success":true}}'
t94_e cop-nameless/events.jsonl '{"type":"tool.execution_start","data":{"toolCallId":"call_N","parentToolCallId":"call_R"}}'
t94_e cop-placeholder/events.jsonl '{"type":"assistant.message","data":{"parentToolCallId":"call_R","model":"unknown"}}'
t94_e cop-placeholder/events.jsonl '{"type":"subagent.completed","data":{"toolCallId":"call_R","model":"gpt-6-astra"}}'
t94_a resumed.jsonl '"gpt-6.3-astra"'; t94_e resumed.jsonl '{"type":"user","message":{"role":"user","content":"round 2"}}'
t94_a placeholder.jsonl '"unknown"'
t94_a restarted.jsonl '"gpt-6.3-astra"'; t94_e restarted.jsonl '{"type":"stream_event","event":{"type":"message_start","message":{"model":"gpt-6.3-astra"}}}'
t94_a nameless.jsonl '"gpt-6.3-astra"' '{"type":"tool_use","id":"t9","input":{}}' tool_use; t94_a nameless.jsonl '"gpt-6.3-astra"'
t94_a mixed.jsonl '"gpt-6"' "$t94_read" tool_use; t94_a mixed.jsonl '"gemini-4-neon"'
t94_e shape.jsonl '{"type":"assistant","message":{"id":"m1","model":"gpt-6.3-astra","stop_reason":"end_turn","content":{"type":"tool_use","name":"Agent"}}}'
t94_e cop-switch/events.jsonl '{"type":"assistant.message","data":{"parentToolCallId":"call_R","model":"claude-haiku-4.5"}}'
t94_e cop-switch/events.jsonl '{"type":"subagent.completed","data":{"toolCallId":"call_R","model":"gpt-6-astra"}}'
t94_e cop-same/events.jsonl '{"type":"assistant.message","data":{"parentToolCallId":"call_R","model":"claude-opus-5.5"}}'
t94_e cop-call/events.jsonl '{"type":"tool.execution_start","data":{"toolCallId":"call_S","toolName":"skill","parentToolCallId":"call_R"}}'
t94_e cop-unknown/events.jsonl '{"type":"assistant.message","data":{"parentToolCallId":"call_R"}}'
t94_check() { # label, wanted last line (prefix), arguments
  local label=$1 want=$2 out rc=0 last; shift 2
  out=$(bash "$t94_v" "$@" 2>&1) || rc=$?
  last=$(printf '%s\n' "$out" | tail -1)
  case "$last" in "$want"*) ;; *) bad "T94 review record: $label" "got '$last', want '$want'"; return ;; esac
  if { [ "$want" = PASS ] && [ "$rc" = 0 ]; } || { [ "$want" != PASS ] && [ "$rc" = 1 ]; }; then ok "T94 review record: $label"
  else bad "T94 review record: $label" "exit $rc after '$last'"; fi
}
if [ ! -f "$t94_v" ]; then bad "T94 review record check" "$t94_v missing"
elif ! command -v python3 >/dev/null 2>&1; then skip "T94 review record check (python3 unavailable)"
else
  t94_o=(--author-family claude-opus)
  t94_check "a finished cross-family review passes" PASS "$t94_fx/valid.jsonl" "${t94_o[@]}"
  t94_check "the author's own family is refused" 'GATE UNSATISFIED: same family as the author: claude-opus' "$t94_fx/same.jsonl" "${t94_o[@]}"
  t94_check "a bare vendor id collides with every line of that vendor" 'GATE UNSATISFIED: same family as the author: claude' "$t94_fx/prefix.jsonl" "${t94_o[@]}"
  t94_check "a second author family is checked too" 'GATE UNSATISFIED: same family as the author: gpt' "$t94_fx/valid.jsonl" "${t94_o[@]}" --author-family gpt
  t94_check "a model switch into the author's family is refused" 'GATE UNSATISFIED: same family as the author: claude-opus' "$t94_fx/switch.jsonl" "${t94_o[@]}"
  t94_check "a switch seen only in a stream event is refused" 'GATE UNSATISFIED: same family as the author: claude-opus' "$t94_fx/streammodel.jsonl" "${t94_o[@]}"
  t94_check "a delegated call is refused" 'GATE UNSATISFIED: forbidden call: Agent' "$t94_fx/s/subagents/agent-r.jsonl" "${t94_o[@]}"
  t94_check "a call seen only in a stream is refused" 'GATE UNSATISFIED: forbidden call: Skill' "$t94_fx/stream.jsonl" "${t94_o[@]}"
  t94_check "a missing model is unknown" 'GATE UNSATISFIED: unknown model' "$t94_fx/nomodel.jsonl" "${t94_o[@]}"
  t94_check "a synthetic model is unknown" 'GATE UNSATISFIED: unknown model' "$t94_fx/synthetic.jsonl" "${t94_o[@]}"
  t94_check "a truncated record proves nothing" 'GATE UNSATISFIED: unreadable record' "$t94_fx/cut.jsonl" "${t94_o[@]}"
  t94_check "a resumed review without an answer does not count" 'GATE UNSATISFIED: the review did not finish' "$t94_fx/resumed.jsonl" "${t94_o[@]}"
  t94_check "a review whose next answer only began does not count" 'GATE UNSATISFIED: the review did not finish' "$t94_fx/restarted.jsonl" "${t94_o[@]}"
  t94_check "a tool call without a name proves nothing" 'GATE UNSATISFIED: unreadable record' "$t94_fx/nameless.jsonl" "${t94_o[@]}"
  t94_check "a review that switched between two other families stands" PASS "$t94_fx/mixed.jsonl" "${t94_o[@]}"
  t94_check "a placeholder model is unknown" 'GATE UNSATISFIED: unknown model' "$t94_fx/placeholder.jsonl" "${t94_o[@]}"
  t94_check "an entry in an unknown shape proves nothing" 'GATE UNSATISFIED: unreadable record' "$t94_fx/shape.jsonl" "${t94_o[@]}"
  t94_check "a review that never finished does not count" 'GATE UNSATISFIED: the review did not finish' "$t94_fx/unfinished.jsonl" "${t94_o[@]}"
  t94_check "an empty record proves nothing" 'GATE UNSATISFIED: unreadable record' "$t94_fx/empty.jsonl" "${t94_o[@]}"
  t94_check "a missing record proves nothing" 'GATE UNSATISFIED: unreadable record' "$t94_fx/none.jsonl" "${t94_o[@]}"
  t94_check "Copilot: a finished cross-family review passes" PASS "$t94_fx/cop/events.jsonl" --call call_R "${t94_o[@]}"
  t94_check "Copilot: the author's own family is refused" 'GATE UNSATISFIED: same family as the author: claude-opus' "$t94_fx/cop-same" --call call_R "${t94_o[@]}"
  t94_check "Copilot: a third family that joins mid-run stands" PASS "$t94_fx/cop-switch" --call call_R "${t94_o[@]}"
  t94_check "Copilot: a nested skill call is refused" 'GATE UNSATISFIED: forbidden call: skill' "$t94_fx/cop-call" --call call_R "${t94_o[@]}"
  t94_check "Copilot: a missing model is unknown" 'GATE UNSATISFIED: unknown model' "$t94_fx/cop-unknown" --call call_R "${t94_o[@]}"
  t94_check "Copilot: a dispatch that never completed does not count" 'GATE UNSATISFIED: the review did not finish' "$t94_fx/cop-unfinished" --call call_R "${t94_o[@]}"
  t94_check "Copilot: a truncated record proves nothing" 'GATE UNSATISFIED: unreadable record' "$t94_fx/cop-cut" --call call_R "${t94_o[@]}"
  t94_check "Copilot: a resumed dispatch without an answer does not count" 'GATE UNSATISFIED: the review did not finish' "$t94_fx/cop-resumed" --call call_R "${t94_o[@]}"
  t94_check "Copilot: a placeholder model is unknown" 'GATE UNSATISFIED: unknown model' "$t94_fx/cop-placeholder" --call call_R "${t94_o[@]}"
  t94_check "a preview vote may come from the author's own family" PASS --vote "$t94_fx/same.jsonl"
  t94_check "Copilot: the closing event of the dispatch keeps the review finished" PASS "$t94_fx/cop-closed" --call call_R "${t94_o[@]}"
  t94_check "Copilot: a tool call without a name proves nothing" 'GATE UNSATISFIED: unreadable record' "$t94_fx/cop-nameless" --call call_R "${t94_o[@]}"
  t94_check "a preview vote by two models is refused" 'GATE UNSATISFIED: a vote needs one model' --vote "$t94_fx/mixed.jsonl"
  t94_check "a preview vote still needs a finished answer" 'GATE UNSATISFIED: the review did not finish' --vote "$t94_fx/unfinished.jsonl"
  t94_check "a preview vote still refuses a delegated call" 'GATE UNSATISFIED: forbidden call: Agent' --vote "$t94_fx/s/subagents/agent-r.jsonl"
  t94_check "Copilot: another dispatch id proves nothing" 'GATE UNSATISFIED: unreadable record' "$t94_fx/cop" --call call_NONE "${t94_o[@]}"
  case_err=""
  t94_out=$(bash "$t94_v" "$t94_fx/s/subagents/agent-r.jsonl" "${t94_o[@]}" 2>&1)
  case "$t94_out" in *'models: gpt-6.3-astra'*'families: gpt'*'child: gemini-4-neon'*) ;; *) case_err="$case_err report:'$(printf '%s' "$t94_out" | tr '\n' ' ')'" ;; esac
  t94_out=$(bash "$t94_v" --models "$t94_fx/switch.jsonl" 2>&1) || case_err="$case_err models-exit"
  [ "$t94_out" = "$(printf 'gpt-6.3-astra | gpt\nus.anthropic.claude-opus-5-5 | claude-opus')" ] || case_err="$case_err models:'$(printf '%s' "$t94_out" | tr '\n' ' ')'"
  bash "$t94_v" --models "$t94_fx/cut.jsonl" >/dev/null 2>&1 && case_err="$case_err models-from-a-cut-record"
  bash "$t94_v" "$t94_fx/valid.jsonl" >/dev/null 2>&1; [ $? = 2 ] || case_err="$case_err no-author-family-accepted"
  bash "$t94_v" "$t94_fx/valid.jsonl" --author-family UNKNOWN >/dev/null 2>&1; [ $? = 2 ] || case_err="$case_err unknown-author-family-accepted"
  bash "$t94_v" --vote "$t94_fx/valid.jsonl" "${t94_o[@]}" >/dev/null 2>&1; [ $? = 2 ] || case_err="$case_err vote-with-author-family-accepted"
  bash "$t94_v" "$t94_fx/cop" "${t94_o[@]}" >/dev/null 2>&1; [ $? = 2 ] || case_err="$case_err copilot-without-call-accepted"
  installer_result "T94 the report names models, families, and child records; --models lists an author's record; missing arguments are refused"
fi

# ---------------------------------------------------------------- T95
# v6.12.0 rule text, one home per rule: label|file|section heading|clause. Each
# clause must stand in its own section, exactly once in the framework, and
# removing it must trip exactly its own label. `!` marks wording that must stay
# gone from the whole file.
t95_check() { # root; prints missing labels, or `ok <n>` after every mutation held
  python3 - "$1" <<'T95_PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
B, R = "skills/fc-build-or-fix/", "skills/fc-build-or-fix/reference/"
PATHS = {"bof": B + "SKILL.md", "gates": R + "gates-and-dispatch.md", "prov": R + "gate-provenance.md",
         "run": R + "run-discipline.md", "small": R + "smallest-change.md", "checks": R + "checks.md",
         "ci": R + "ci-changes.md", "vote": R + "preview-vote.md", "complex": R + "complex-track.md",
         "ship": "skills/fc-ship/SKILL.md", "qa": "agents/fc-qa-code.md", "pm": "agents/fc-pm.md",
         "designer": "agents/fc-designer.md", "hook": "hooks/routing.json"}
RULES = """
light-row|bof|## Step 1 — pick a track|| **Light** | Small, reversible runtime or config change; known cause; one obvious fix | none | 1 |
light-limits|bof|## Step 1 — pick a track|**Light** takes only the runtime and config changes from that list, never a user-visible interface.
light-announce|bof|## Step 1 — pick a track|Select it yourself and announce it in one line.
light-escalate|bof|## Step 1 — pick a track|Coupling, doubt, or a design choice moves it to Standard.
light-test|bof|### Light|Write the failing test, watch it fail, make the fix per
light-suite|bof|### Light|Run the full suite and paste its output.
light-review|bof|### Light|Dispatch `feature-crew:fc-qa-code` once in one-clue mode, with the request as the spec
light-skips|bof|### Light|No approval, research, panel, questions, spec, or designer.
faster-may|bof|## Step 1 — pick a track|"Faster" may drop research, the panel, and optional dispatches, and move eligible work to Light; name in one line what you dropped.
faster-never|bof|## Step 1 — pick a track|It never drops the failing test, the cross-family review, verification evidence, or CI on the exact head.
follow-recheck|bof|## Step 1 — pick a track|Pick the track again when this step rules out the current one, or when the request is a new subsystem, security or data-integrity work, or larger than the current work.
follow-lines|bof|## Step 1 — pick a track|Otherwise write three lines before the first edit: what will change; what the user loses or what gets worse, or "nothing"; and the one open choice with your recommendation, which autonomy decides and records.
follow-same|bof|## Step 1 — pick a track|The tests, the full suite, and the review stay the same; one that removes or weakens a check gets the spec audit first.
follow-hook|hook||Size a follow-up to running work there too.
weaken-list|bof|## Step 1 — pick a track|removing, skipping, narrowing, or weakening a test, check, gate, or review
weaken-not|bof|## Step 1 — pick a track|An expectation updated for approved behavior does not count.
weaken-audit|gates|## Cross-family audit at hard gates|A spec, or a later change to it such as a follow-up, that removes or weakens a check lists each one and what still covers it. The auditor verifies that list in the code before the edit, on every track.
verify-vote|vote|## Vote|Check each vote's record with `verify-review.sh --vote <record>`
judge-by-blocking|bof|### Standard|Judge each finding by the blocking rule in *One-clue mode*: fix what blocks; accept the rest with a reason.
ui-dispatch-small|bof|### Standard|For a new screen, layout, or interaction (gate 2), dispatch `feature-crew:fc-designer` in brief mode
ui-evidence|bof|## Hard gates|The question carries the preview file or the rendered output itself, never only a description, and shows the everyday screen before and after beside the new state; captured terminal output counts.
ui-record|bof|## Hard gates|The gate record names that file or output; without it, no production edit.
ui-small|bof|## Hard gates|A text or row change inside an existing layout needs only this output, from a throwaway copy, and the normal review: no brief, options, critique, or vote.
ui-small-autonomy|bof|## Hard gates|Under autonomy, record your own approval of it.
ui-full|bof|## Hard gates|A new screen, layout, or interaction, or doubt about which it is, takes every step.
ui-preview-everyday|designer|## Brief mode|the everyday screen before and after the change
vote-scope|vote|# Preview vote|only when a new screen, layout, or interaction is built under autonomy
gate4-base|bof|## Hard gates|or every failure is proven to exist on the base commit per [reference/checks.md](reference/checks.md)
pm-gate4|pm|## User override|They may not waive verification evidence and the suite rule (hard gate 4), spec compliance, or Complex Tech Lead approval.
review-blocks|gates|## One-clue mode|A finding blocks when a normal user on a supported setup would meet it, or when it is a security or data-loss problem or an unmet or untested requirement.
review-accept|gates|## One-clue mode|The dispatcher may accept any other finding with one line of reason in the gate record and the PR.
review-later|gates|## One-clue mode|A later round gets the accepted list and only the new diff.
review-last|gates|## One-clue mode|The third round is the last: a finding that still blocks stops the work and goes to the user, and never passes.
qa-blocks|qa|## Rules|**CRITICAL** = it blocks: a bug that a normal user on a supported setup would meet, or a security, data-loss, or spec gap.
qa-accepted|qa|## Rules|Do not raise a finding from the accepted list again.
qa-light|qa|# QA Code Quality Reviewer|**Light track** — the request is the spec; check it and the quality.
helper-folder|gates|## Dispatch rules|Name a scratch folder of its own in every dispatch; the agent may delete only inside it.
helper-silent|gates|## Dispatch rules|Check any dispatch that has been silent for 10 minutes.
verify-first|gates|## Cross-family audit at hard gates|No verdict counts before [verify-review.sh](../../../scripts/verify-review.sh) prints `PASS` for it against every author family (`--vote` for a preview vote).
verify-usage|prov|## Read the record|`verify-review.sh <record> --author-family <family>`
verify-copilot|prov|## Copilot CLI record|`verify-review.sh <events.jsonl> --call <toolCallId> --author-family <family>`
cost-script|gates|## Cost telemetry|[cost-report.sh](../../../scripts/cost-report.sh)
cost-never-blocks|gates|## Cost telemetry|What it cannot read becomes `?`; a missing cost never blocks.
steps-listed|run|## Checkpoint|When the track starts, list its remaining required steps, through `/fc-ship` and `/fc-clean`, and mark each done, not needed, or skipped, with a reason.
steps-allowed|run|## Checkpoint|Only a step that the user or a rule lets you drop may be skipped: a hard gate or required review marked skipped, or a step without a mark, blocks the done claim.
steps-told|run|## Checkpoint|Tell the user about a skip when it happens.
report-skipped|run|## Change size|End every final report with one line, `Skipped:` (each skipped step, or "none") and `Not checked:`
product-run|run|## Runtime proof|Before a release, or when several parts merge into one branch, also run the built, packaged product once on each supported system CI offers, through its main user actions, with one time measurement against the previous release.
load-checks|run|## Failing checks|When a test fails or generated cases are your evidence, load [checks.md](checks.md).
load-ci|run|## Failing checks|Only when the diff touches CI workflow files, load [ci-changes.md](ci-changes.md) and paste it into the review dispatch.
issue-target|run|## Filing issues|Name the target repository in one line first; if the conversation fits more than one, ask.
issue-search|run|## Filing issues|Search open and recently closed issues, and add evidence to a match instead of filing.
issue-recheck|run|## Filing issues|Search again right after filing; if two match, keep the lower number and close only the one this session opened.
issue-hook|hook||Before filing an issue, name its repository (ask if two fit) and search for duplicates.
sibling-search|small|## Complete, not lazy|When a change adds, renames, or removes a named thing (a job, key, flag, file, or command), search the whole repository for that name and for its siblings in the same list, and run every test that mentions them.
delete-list|small|## Broad deletion|show a grouped list before the first deletion: what goes and how each group was proven unused, and what stays although it looks unused.
delete-ask|small|## Broad deletion|Ask about groups that no tool can prove unused, such as legal, packaging, and contributor files.
delete-autonomy|small|## Broad deletion|Under autonomy, delete only what is proven unused and report the rest.
delete-named|small|## Broad deletion|A file the user named needs no list.
red-base|checks|## The suite already fails|run the failing tests on the base commit in a separate worktree
red-valid|checks|## The suite already fails|The comparison counts only if both sides built and report how many tests ran; otherwise it proves nothing and blocks.
red-compare|checks|## The suite already fails|Compare each failure's name and reason.
red-repeat|checks|## The suite already fails|Repeat a test that fails on one side only on both sides, over many seeds where it takes them, before you call it new or old.
red-new|checks|## The suite already fails|New failures block.
red-report|checks|## The suite already fails|List the old ones in the PR and the final report and offer to file them; never call the suite green, and required CI checks still have to pass.
flake-cause|checks|## A failure that comes and goes|A pass in another run is not an explanation.
flake-look|checks|## A failure that comes and goes|search earlier failed runs for the same signature and read the code path it shows
flake-unexplained|checks|## A failure that comes and goes|Without a cause, say "unexplained", never "flake", and offer to file it.
flake-blocks|checks|## A failure that comes and goes|It blocks the merge if the change could have caused it; otherwise name it in the report.
gen-report|checks|## Generated cases|the number of distinct cases, not iterations; proof that the check fails on a known or planted bug; and one line on what the generator cannot produce.
gen-repeat|checks|## Generated cases|A generator that repeats itself backs no done claim.
gen-extend|checks|## Generated cases|When a review finds a shape the generator missed, extend the generator until it reproduces the bug, then fix it.
ci-setup|ci|# CI changes|Compare the shell, environment variables, machine type, architecture, working directory, and conditions of every moved step.
ci-differences|ci|# CI changes|Each difference is deliberate and written down.
ci-visible|ci|# CI changes|A merged job does not hide a later failure, and no condition skips a check silently.
ci-proof|ci|# CI changes|Local tests of a workflow file prove nothing about the hosted run; wait for one.
ci-speed|ci|# CI changes|Claim a speedup only from the time and cost of real runs before and after.
ship-close|ship|## 1 — Authorize|Closing a pull request or issue, or cancelling a run, that this task did not create needs its own approval; its own superseded runs it may cancel.
ship-finish|ship|## 1 — Authorize|"No open pull requests" means finish them: closing one unmerged is a different outcome, so ask.
ship-leave|ship|## 1 — Authorize|Under autonomy leave it open, or merge it when the goal covers that, and report it.
ship-early|ship|## 2 — Push|An early push, only when the user prefers one, needs the name search of [smallest-change.md](../fc-build-or-fix/reference/smallest-change.md) with the tests it finds, lint, and the tests of the changed code to pass; report what has not run yet.
ship-early-not-done|ship|## 2 — Push|It is never a done claim: the merge still needs the full suite or green CI on the exact reviewed head.
ship-preflight|ship|## 2 — Push|`bash <scripts>/ci-watch.sh --preflight`
ship-preflight-ask|ship|## 2 — Push|tell the user about every `warn:` line and ask them to check the Actions tab
ship-expect|ship|## 3 — Watch CI|Name every workflow this push must start, from each file's triggers and filters
ship-only-passed|ship|## 4 — Read the outcome|Only `passed` allows a merge or a tag.
ship-no-ci|ship|## 4 — Read the outcome|`no-ci`, and `none-expected` once you have confirmed it, ship on the local suite.
ship-not-started|ship|## 4 — Read the outcome|`not-started` is neither a pass nor "no checks"
ship-product|ship|## 7 — Release|run the whole product once as *Runtime proof* in [run-discipline.md](../fc-build-or-fix/reference/run-discipline.md) says
ship-unrelated|ship|## 5 — Failure|A failure that `checks.md` lets pass still needs green required checks on the exact reviewed head.
ship-flake|ship|## 5 — Failure|Before calling a failure a flake, follow [checks.md](../fc-build-or-fix/reference/checks.md).
ship-method|ship|## 6 — Merge|the repository's written rule; else `--merge` when the PR carries a merge commit that brings in another repository's history; else `--squash`, or a method GitHub allows when it forbids that.
ship-method-report|ship|## 6 — Merge|Name the method and its reason in the report.
ship-keep-merge|ship|## 6 — Merge|A PR whose merge commit must survive is updated with `git merge origin/<base>` and a plain push instead, never a rebase.
ship-cost|ship|## 6 — Merge|`bash <scripts>/cost-report.sh --pr <pr> <session record>`
ship-post-merge|ship|## 6 — Merge|`bash <scripts>/ci-watch.sh --ref <base> --head <merge-commit> --expect <file>`
ship-release-watch|ship|## 7 — Release|`bash <scripts>/ci-watch.sh --ref <tag> --head <merge-commit> --expect <file>`
!no-polling|ship||No custom polling script
!no-loops|ship||No loops.
!always-squash|ship||gh pr merge <pr> --squash
!gh-watch|ship||gh pr checks <pr> --watch
!jq-models|prov||jq -r
"""
rules = [r.split("|", 3) for r in RULES.strip().splitlines()]
texts = {}
for key, path in PATHS.items():
    try: texts[key] = (root / path).read_text(encoding="utf-8")
    except OSError: texts[key] = ""
def section(text, heading):
    if not heading: return text
    level, out, on = heading.split(" ")[0], [], False
    for line in text.splitlines():
        if line == heading: on = True; continue
        if on and line.startswith("#") and len(line.split(" ")[0]) <= max(len(level), 2): break
        if on: out.append(line)
    return "\n".join(out)
def missing(texts):
    bad = []
    for label, key, heading, clause in rules:
        if label.startswith("!"):
            if clause in texts[key]: bad.append(label)
        elif clause not in section(texts[key], heading): bad.append(label)
    return bad
bad = missing(texts)
framework = "\n".join(p.read_text(encoding="utf-8") for d in ("agents", "skills") for p in sorted((root / d).rglob("*.md")))
for label, key, _, clause in rules:
    if key != "hook" and not label.startswith("!") and framework.count(clause) > 1: bad.append(f"stated-twice:{label}")
if bad: print(" ".join(bad)); sys.exit(1)
for label, key, _, clause in rules:
    changed = dict(texts, **{key: texts[key] + "\n" + clause if label.startswith("!") else texts[key].replace(clause, "")})
    got = missing(changed)
    if got != [label]: print(f"mutation:{label}:{','.join(got) or 'survived'}"); sys.exit(1)
print(f"ok {len(rules)}")
T95_PY
}
if ! command -v python3 >/dev/null 2>&1; then skip "T95 v6.12.0 rules (python3 unavailable)"
else
  t95_out=$(t95_check . 2>&1)
  case "$t95_out" in
    'ok '*) ok "T95 v6.12.0 rules: ${t95_out#ok } clauses in their own sections, stated once, each caught by its own removal mutation" ;;
    *) bad "T95 v6.12.0 rules" "issues: $t95_out" ;;
  esac
fi

# ---------------------------------------------------------------- T96
# The three scripts run from an installed copy (#120): the plugin cache holds
# the whole repository, so each link from a skill must resolve there, from a
# path with a space and from another working directory.
case_err=""
t96_root=$(mktemp -d)
CLEANUP_PATHS+=("$t96_root")
t96_home="$t96_root/plugin cache/feature-crew"; mkdir -p "$t96_home" "$t96_root/elsewhere"
cp -R skills scripts agents hooks "$t96_home/"
t96_run() { # wanted exit, label, command...
  local want=$1 label=$2 rc=0; shift 2
  (cd "$t96_root/elsewhere" && "$@") > "$t96_root/out" 2>&1 || rc=$?
  [ "$rc" = "$want" ] || case_err="$case_err $label:exit-$rc:$(head -1 "$t96_root/out")"
}
for t96_link in "skills/fc-ship/SKILL.md ci-watch.sh ../../scripts" "skills/fc-ship/SKILL.md cost-report.sh ../../scripts" \
    "skills/fc-build-or-fix/reference/gates-and-dispatch.md verify-review.sh ../../../scripts" \
    "skills/fc-build-or-fix/reference/gates-and-dispatch.md cost-report.sh ../../../scripts"; do
  read -r t96_doc t96_script t96_rel <<< "$t96_link"
  grep -qF "]($t96_rel/$t96_script)" "$t96_home/$t96_doc" || case_err="$case_err no-link:$t96_doc:$t96_script"
  [ -f "$t96_home/$(dirname "$t96_doc")/$t96_rel/$t96_script" ] || case_err="$case_err dead-link:$t96_doc:$t96_script"
done
t96_run 2 watch bash "$t96_home/skills/fc-ship/../../scripts/ci-watch.sh"
grep -q '^usage: ci-watch.sh' "$t96_root/out" || case_err="$case_err watch-no-usage"
t96_run 0 cost bash "$t96_home/skills/fc-ship/../../scripts/cost-report.sh" --line "$t88_fx/copilot"
grep -q '^Cost: 2 dispatches' "$t96_root/out" || case_err="$case_err cost-no-line"
t96_run 0 verify bash "$t96_home/skills/fc-build-or-fix/reference/../../../scripts/verify-review.sh" "$t94_fx/valid.jsonl" --author-family claude-opus
grep -qF "the skills' scripts run from the install\" scripts_run" scripts/check-hosts.sh || case_err="$case_err real-installs-unchecked"
installer_result "T96 the scripts run from an installed plugin copy, through the links the skills carry"

echo
if [ "$SKIP" -gt 0 ]; then
  echo "== ${PASS} passed, ${FAIL} failed, ${SKIP} SKIPPED (coverage incomplete) =="
else
  echo "== ${PASS} passed, ${FAIL} failed =="
fi
[ "$FAIL" -eq 0 ]