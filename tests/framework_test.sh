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
# override. v6.6.0 (#83-#85) shrank the total to 1286, so the ratchet tightens
# to 1287.
total=$(framework_files | xargs wc -l | tail -1 | awk '{print $1}')
if [ "${total:-99999}" -le 1500 ] && [ "${total:-99999}" -lt 1287 ]; then
  ok "T2 framework total = ${total} (<=1500, and < 1287 baseline)"
else
  bad "T2 framework total" "total=${total}; need <=1500 AND <1287 (baseline before this change)"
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
rule=$(sed -n '/^## Cross-family audit/,/^## Dispatch/p' "$b")
echo "$rule" | grep -qi 'collision\|same family'   || t24_err="$t24_err no-collision-check"
echo "$rule" | grep -qi 'unsatisfied'              || t24_err="$t24_err collision-not-recorded"
echo "$rule" | grep -qi 'exempt'                   || t24_err="$t24_err exemption-unstated"
# The FLOW must cite the exemption, not merely contain the word somewhere. A
# loose 'exemption' alternative here was satisfied by the rule itself and by
# "Just Do It is exempt" -- neither of which is step 3 -- so stripping step 3's
# clause left this green. Match the exact phrase step 3 uses.
grep -qF 'one of the two exemptions' "$b" || t24_err="$t24_err flow-does-not-cite-exemption"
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
  'Exception: the blind second design runs alongside the first ([reference/design-check.md](reference/design-check.md))'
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
  t61_texts+=("$(cat "$t61_doc" 2>/dev/null)")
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
selector=$(sed -n '/^## Cross-family audit/,/^## Dispatch/p' "$b")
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
echo "$selector" | grep -qF '(reference/gate-provenance.md)' \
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
# Each selector clause is pinned literally, so rewriting one (an unauthorized
# refusal rerouted, a verdict re-dispatched, a lost family requirement) fails
# its own check, not just a regex. Candidates come only from local model lists
# and APIs; no model is named (#83). Refusal handling distinguishes interactive
# stop from active goal-mode provider-authorized, route-guaranteed retry (#84, #88).
t32_pair_labels=(
  build-candidates candidate-sources request-own-way candidates-recorded no-outside-candidate
  record-before-verdict failover-next-candidate verified-verdict-stands
  refusal-precedence refusal-interactive-stops refusal-goal-authorized refusal-otherwise-stops
  refusal-third-family-restricted alias-scope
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
  'A provider safety, safeguard, or content-filter refusal takes precedence over generic errors or incomplete records in every mode and never falls through to generic error failover.'
  'Outside active goal mode (`/goal` or Copilot autopilot) — including an interactive session with "you handle all" — any refusal stops the step and is reported to the human, with zero alternate dispatches.'
  'In active goal mode, auto-retry the unchanged request once per untried qualifying candidate outside the author family set only when trusted provider metadata explicitly authorizes fallback to that destination, the dispatch route is constrained to that destination before sending, no host or guardrail instruction forbids retrying, and no substantive output or tool effect occurred; record the refusal cause and `from → to`, verify the replacement'"'"'s recorded model matches that authorized destination before counting its verdict, and keep any subsequent failover on that step restricted to provider-authorized destinations rather than generic failover.'
  'Otherwise — including a bare filter code, assistant prose, missing metadata, an unguaranteed route, a binding denial, post-output refusal, or exhaustion — stop with `GATE UNSATISFIED` and zero alternate dispatches (and zero further dispatches on a post-send unauthorized recorded substitution); never rewrite the prompt to evade a filter.'
  'A third family is recorded as a substitution and stands on non-refusal dispatches; never reject it merely for differing from the requested alias, whereas a refusal retry requires the recorded model to match the provider-authorized destination.'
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
t32_dispatch=$(sed -n '/^## Dispatch rules/,/^## /p' "$b")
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
  # Rewrites that reroute an interactive/unauthorized/unguaranteed refusal,
  # re-dispatch a verdict, or freeze the list must fail.
  for t32_case in 'refusal-rerouted-interactive|any refusal stops the step and is reported to the human, with zero alternate dispatches.|any refusal retries on the next candidate.|refusal-interactive-stops' \
                  'refusal-you-handle-all-retries|including an interactive session with "you handle all"|excluding an interactive session with "you handle all"|refusal-interactive-stops' \
                  'refusal-route-unguaranteed|the dispatch route is constrained to that destination before sending,|the dispatch route may substitute any alias,|refusal-goal-authorized' \
                  'refusal-sticky-failover-dropped|keep any subsequent failover on that step restricted to provider-authorized destinations rather than generic failover.|fall back to generic failover on any subsequent error.|refusal-goal-authorized' \
                  'refusal-third-family-stands|stands on non-refusal dispatches; never reject it merely for differing from the requested alias, whereas a refusal retry requires the recorded model to match the provider-authorized destination.|stands; never reject it merely for differing from the requested alias.|refusal-third-family-restricted' \
                  'refusal-missing-metadata-retries|missing metadata, an unguaranteed route,|only on explicit denial,|refusal-otherwise-stops' \
                  'refusal-post-send-further-dispatch|zero further dispatches on a post-send unauthorized recorded substitution|retry another candidate on a post-send unauthorized recorded substitution|refusal-otherwise-stops' \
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
echo "$selector" | grep -qF '(reference/gate-provenance.md)' \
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
complex_example=$(sed -n '/^## Worked example/,/^## /p' skills/fc-build-or-fix/reference/complex-track.md)
echo "$complex_example" | grep -qE '^> .*fc-architect.*requested as the session family.s first candidate' \
  || t55_err="$t55_err example-architect-changes-session-family"
echo "$complex_example" | grep -qE '^> .*Developers requested as the session family.s first candidate' \
  || t55_err="$t55_err example-developers-change-session-family"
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
t55_build_text=$(cat skills/fc-build-or-fix/SKILL.md)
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
t70_docs=(bof qacode qaspec review research brainstorm complex meta grill lead architect pm developer)
# label|doc|section start|section end|clause
t70_rules=(
  'bof-description-routes|bof|^name: fc-build-or-fix$|^---$|Do NOT use for an open question whose primary need is facts (look them up, or use /fc-research), an approach (use /fc-brainstorm), or review of an artifact this pipeline did not produce (use /fc-review).'
  'qa-verdict-lists-blockers|bof|^## One-clue mode$|^## |List every blocking finding, each CRITICAL and each unmet or untested requirement, because each one blocks on its own; otherwise report the single most material finding.'
  'qa-code-lists-blockers|qacode|^## Report format$|^## |List every CRITICAL finding and, on Standard, every spec gap, one block each: each blocks on its own.'
  'qa-spec-lists-violations|qaspec|^## Report format$|^## |List every violated or untested requirement, one block each: each one blocks the gate on its own, and nothing collects deferred findings.'
  'review-reports-every-finding|review|^## 3 — Report$|^## |Report every finding that has a failure scenario; keep lower-severity ones to one line each.'
  'research-worker-no-padding|research|^## Phase 1|^## |Do not synthesize, do not recommend. If a search returns nothing relevant, say so explicitly rather than padding.'
  'research-synthesis-concise|research|^## Phase 2|^## |Surface disagreements between inputs rather than averaging them. Keep it concise.'
  'brainstorm-comparable-length|brainstorm|^## 2 — Panel$|^## |argue your stance. Keep it short enough to compare side by side.'
  'cost-line|bof|^## Cost telemetry$|^## |Standard and Complex append `Cost: <N> dispatches, ~<T> dispatch tokens, ~<M> min wall-clock, models: <recorded models>` to the PR description'
  'cost-tokens-once-per-message-id|bof|^## Cost telemetry$|^## |Sum `.message.usage` tokens once per unique `.message.id` in each dispatch record'
  'cost-unknown-usage|bof|^## Cost telemetry$|^## |write `?` for `<T>` when a record has no usage.'
  'cost-recorded-models|bof|^## Cost telemetry$|^## |Name the models those records show, not the requested aliases.'
  'complex-cost-pointer|complex|^## Flow$|^## |Append the `Cost:` line defined in `/fc-build-or-fix` to the PR description.'
  'research-cost-line|research|^## Output$|^## |Cost: <N> dispatches, ~<T> dispatch tokens, ~<M> min wall-clock, models: <recorded models>'
  'complex-example-family-note|complex|^## Worked example$|^## |Families A and B stand for whatever the candidate list holds; the records decide the families.'
  'complex-example-failover|complex|^## Worked example$|^## |hits a rate limit, so the next candidate outside family A reviews it and the substitution is recorded'
  'complex-example-cost|complex|^## Worked example$|^## |`Cost: 18 dispatches, ~30M dispatch tokens, ~3h wall-clock, models: <family A> + <family B> (recorded)`'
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
t54_heads=$(grep -E '^#{1,6} ' README.md | tr '\n' '|')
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
# fc-ship (#39) finishes a PR with no polling loop: the main agent watches CI
# in the background, reads real states when the watch exits, and merges only a
# head that contains the base tip. T9 and T13 are replayed on scratch copies so
# fc-ship cannot slip past either. As in T55, every section-scoped literal has
# a removal mutation that must trip exactly its own label. The behavior half
# runs the documented commands against a gh stand-in with gh 2.101.0's
# observable contract (a CANCELLED check exits 0, --fail-fast stops at the first
# failure, no checks is an error) and a scratch origin, so dropping a flag or
# the eligibility check fails here.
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
  watch-record-head watch-main-agent-background watch-required-fallback
  outcome-read-real-states outcome-read-commands outcome-report-each outcome-rearm-once outcome-no-loops
  failure-log-evidence failure-callback-route failure-resume-new-head
  merge-reverify merge-base-tip merge-push-feature-only merge-rebase-rerun merge-conflict-rereview merge-pinned-squash
  merge-confirm-tree merge-mismatch-stops
  release-only-approved release-tag-last-watch
  cleanup-mandatory cleanup-handoff
  build-or-fix-hands-off readme-direct-command readme-skill-count banner-sh banner-ps1
)
t64_sections=(auth auth watch watch watch outcome outcome outcome outcome outcome
  failure failure failure merge merge merge merge merge merge merge merge release release
  cleanup cleanup standard commands layout sh ps1)
t64_rules=(
  'Commit, push, PR, merge, and tag/publish are separate authorizations; none implies another.'
  'Ask for every missing approval in one question up front, then do only what is approved.'
  'After each push, record the head SHA.'
  'The main agent itself — never a subagent, because a background task notifies whoever started it — starts one background watch on the recorded head, `gh pr checks <pr> --watch --fail-fast --required --interval 30`, and keeps working meanwhile.'
  'When gh reports no required checks, watch all checks instead: drop `--required` here and when reading states.'
  'When the watch exits, read the actual check states and the PR head; the exit code cannot tell success from cancellation, and the watch follows the latest PR commit.'
  'Run `gh pr checks <pr> --required --json name,state,bucket,link` and `gh pr view <pr> --json headRefOid,state,mergeCommit`.'
  'Report each outcome: failure (immediately, via `--fail-fast`), success, cancelled, action-required, timed out, no checks, API error, head changed, PR closed or merged.'
  'A watcher error or time limit re-arms once, then reports.'
  'No loops.'
  'Fetch `gh run view <id> --log-failed`, taking the run id from the failed check link.'
  'Return head, run, and log evidence to the calling flow, which routes it to `/fc-debug` and fixes under its own gates; invoked directly, fc-ship routes it itself.'
  'Shipping resumes only on a new, verified head.'
  'Right before the irreversible step, re-verify head, gates, and approval.'
  'Run `git fetch origin <base>` and require the PR head to contain the current base tip: `git merge-base --is-ancestor origin/<base> <head>`.'
  'If the base advanced: rebase and push only the feature branch with `git push --force-with-lease=<branch>:<old-head> origin <branch>` (fc-ship never pushes the base)'
  'rerun the full suite and CI on the new head, and compare with `git range-diff origin/<base> <old-head> <head>`.'
  'Parts changed by conflict resolution get a cross-family re-review (selector in `/fc-build-or-fix`).'
  'Then run `gh pr merge <pr> --squash --match-head-commit <sha>` with no bypass (`--admin`, `--auto`) and no `--delete-branch`.'
  'Confirm the merge through PR metadata (`state` is `MERGED`), fetch the base, and verify the merged tree equals the head tree: `git diff --quiet <head> <merge-commit>`.'
  'If it still differs: stop and report; the goal is unfinished, so do not clean up.'
  'Release only when approved:'
  'tag the verified base commit, push the tag last, watch the release run in the background (`gh run watch <id> --exit-status`), and verify the published body.'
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
  watch=$(printf '%s\n' "$1" | sed -n '/^## 2 — Watch CI asynchronously/,/^## /p')
  outcome=$(printf '%s\n' "$1" | sed -n '/^## 3 — Read the outcome/,/^## /p')
  failure=$(printf '%s\n' "$1" | sed -n '/^## 4 — Failure/,/^## /p')
  merge=$(printf '%s\n' "$1" | sed -n '/^## 5 — Merge/,/^## /p')
  release=$(printf '%s\n' "$1" | sed -n '/^## 6 — Release/,/^## /p')
  clean=$(printf '%s\n' "$1" | sed -n '/^## 7 — Clean up/,/^## /p')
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

# Behavior: a gh stand-in that keeps gh 2.101.0's observable contract.
cat > "$t64_root/bin/gh" <<'STUB'
#!/usr/bin/env bash
# gh stand-in for T64; scenario files live in $T64_CASE. A checks row is
# name|required|state,state,...|link: the comma list is the poll sequence and
# its last state repeats. A watch advances polls until nothing is pending, or
# until a failure under --fail-fast; a later read sees that same poll.
set -u
c="${T64_CASE:?}"
die() { printf '%s\n' "$1" >&2; exit "${2:-1}"; }
sorted() { printf '%s\n' "${1//,/ }" | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' '; }
pr_head() { git --git-dir="$c/origin.git" rev-parse refs/heads/feature; }
snapshot() { # required-only (0/1), poll index
  local name req states link state bucket list idx
  rows=(); kept=0; failed=0; pending=0; total=0
  while IFS='|' read -r name req states link; do
    [ -n "$name" ] || continue
    total=$((total + 1))
    if [ "$1" = 1 ] && [ "$req" != yes ]; then continue; fi
    IFS=',' read -r -a list <<< "$states"
    idx=$2; [ "$idx" -lt "${#list[@]}" ] || idx=$((${#list[@]} - 1))
    state=${list[$idx]}
    case "$state" in
      SUCCESS) bucket=pass ;;
      SKIPPED|NEUTRAL) bucket=skipping ;;
      ERROR|FAILURE|TIMED_OUT|ACTION_REQUIRED) bucket=fail; failed=$((failed + 1)) ;;
      CANCELLED) bucket=cancel ;;
      *) bucket=pending; pending=$((pending + 1)) ;;
    esac
    rows[$kept]="$name|$state|$bucket|$link"; kept=$((kept + 1))
  done < "$c/checks"
  [ "$total" -gt 0 ] || die "no checks reported on the 'feature' branch"
  [ "$kept" -gt 0 ] || die "no required checks reported on the 'feature' branch"
}
checks() {
  local pr="" watch=0 failfast=0 required=0 interval="" json="" poll f v obj out="" i
  local name state bucket link
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --watch) watch=1 ;;
      --fail-fast) failfast=1 ;;
      --required) required=1 ;;
      --interval|-i) interval="${2-}"; shift ;;
      --json) json="${2-}"; shift ;;
      -*) die "unknown flag: $1" ;;
      *) pr="$1" ;;
    esac
    shift
  done
  [ "$pr" = 7 ] || die "no pull requests found for branch \"$pr\""
  if [ -n "$json" ] && [ "$watch" = 1 ]; then die 'cannot use `--watch` with `--json` flag'; fi
  if [ "$failfast" = 1 ] && [ "$watch" = 0 ]; then die 'cannot use `--fail-fast` flag without `--watch` flag'; fi
  if [ -n "$interval" ] && [ "$watch" = 0 ]; then die 'cannot use `--interval` flag without `--watch` flag'; fi
  case "$interval" in *[!0-9]*) die "invalid argument \"$interval\" for \"-i, --interval\" flag" ;; esac
  for f in ${json//,/ }; do
    case "$f" in bucket|link|name|state) ;; *) die "Unknown JSON field: \"$f\"" ;; esac
  done
  if [ "$watch" = 1 ] && [ -s "$c/watch-errors" ] && [ "$(cat "$c/watch-errors")" -gt 0 ]; then
    echo $(( $(cat "$c/watch-errors") - 1 )) > "$c/watch-errors"
    die 'HTTP 502: Bad Gateway (https://api.github.com/graphql)'
  fi
  poll=$(cat "$c/poll")
  snapshot "$required" "$poll"
  while [ "$watch" = 1 ] && [ "$pending" -gt 0 ]; do
    if [ "$failfast" = 1 ] && [ "$failed" -gt 0 ]; then break; fi
    poll=$((poll + 1))
    [ "$poll" -le 20 ] || die 'stand-in: checks never settled' 124
    snapshot "$required" "$poll"
  done
  echo "$poll" > "$c/poll"
  for ((i=0; i<kept; i++)); do
    IFS='|' read -r name state bucket link <<< "${rows[$i]}"
    if [ -z "$json" ]; then printf '%s\t%s\t%s\n' "$name" "$bucket" "$link"; continue; fi
    obj=""
    for f in $(sorted "$json"); do
      case "$f" in bucket) v=$bucket ;; link) v=$link ;; name) v=$name ;; state) v=$state ;; esac
      obj="$obj${obj:+,}\"$f\":\"$v\""
    done
    out="$out${out:+,}{$obj}"
  done
  if [ -n "$json" ]; then printf '[%s]\n' "$out"; exit 0; fi
  if [ "$failed" -gt 0 ]; then exit 1; fi
  if [ "$pending" -gt 0 ]; then exit 8; fi
  exit 0
}
view() {
  local pr="" json="" f out="" merged=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --json) json="${2-}"; shift ;;
      -*) die "unknown flag: $1" ;;
      *) pr="$1" ;;
    esac
    shift
  done
  [ "$pr" = 7 ] || die "no pull requests found for branch \"$pr\""
  [ -n "$json" ] || die 'stand-in: only --json output is modeled'
  [ -f "$c/merge-oid" ] && merged=$(cat "$c/merge-oid")
  for f in $(sorted "$json"); do
    case "$f" in
      headRefOid) out="$out${out:+,}\"headRefOid\":\"$(pr_head)\"" ;;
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
  local pr="" squash=0 match="" base tree commit out
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --squash|-s) squash=1 ;;
      --match-head-commit) match="${2-}"; shift ;;
      --admin|--auto|--delete-branch|-d) printf '%s\n' "$1" >> "$c/bypass" ;;
      -*) die "unknown flag: $1" ;;
      *) pr="$1" ;;
    esac
    shift
  done
  [ "$pr" = 7 ] || die "no pull requests found for branch \"$pr\""
  [ "$squash" = 1 ] || die '--merge, --rebase, or --squash required when not running interactively'
  [ "$(cat "$c/pr-state")" = OPEN ] || die 'Pull request #7 is not open'
  if [ -n "$match" ] && [ "$match" != "$(pr_head)" ]; then
    die 'GraphQL: Head branch was modified. Review and try the merge again. (mergePullRequest)'
  fi
  base=$(git --git-dir="$c/origin.git" rev-parse refs/heads/main) || die 'stand-in: no base'
  out=$(git --git-dir="$c/origin.git" merge-tree --write-tree "$base" "$(pr_head)") \
    || die 'Pull request #7 is not mergeable: the merge commit cannot be cleanly created.'
  read -r tree <<< "$out"
  commit=$(git --git-dir="$c/origin.git" commit-tree "$tree" -p "$base" -m 'feature (#7)') \
    || die 'stand-in: commit failed'
  git --git-dir="$c/origin.git" update-ref refs/heads/main "$commit" "$base" || die 'stand-in: update-ref failed'
  echo MERGED > "$c/pr-state"
  echo "$commit" > "$c/merge-oid"
  printf 'Squashed and merged pull request #7\n'
}
run_view() {
  local id="" logfailed=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --log-failed) logfailed=1 ;;
      -*) die "unknown flag: $1" ;;
      *) id="$1" ;;
    esac
    shift
  done
  [ "$logfailed" = 1 ] || die 'stand-in: only --log-failed is modeled'
  [ -f "$c/run-$id.log" ] || die 'failed to get run: HTTP 404: Not Found'
  cat "$c/run-$id.log"
}
case "${1-} ${2-}" in
  'pr checks') shift 2; checks "$@" ;;
  'pr view') shift 2; view "$@" ;;
  'pr merge') shift 2; merge "$@" ;;
  'run view') shift 2; run_view "$@" ;;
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
  c=${c//'<pr>'/7}; c=${c//'<base>'/main}; c=${c//'<old-head>'/$t64_old}
  c=${c//'<head>'/$t64_head}; c=${c//'<sha>'/$t64_sha}
  c=${c//'<merge-commit>'/$t64_mergeoid}; c=${c//'<id>'/$t64_id}; c=${c//'<branch>'/feature}
  printf '%s\n' "$c"
}
t64_run() { # command template; run in the work clone with the stand-in first on PATH
  local cmd words
  cmd=$(t64_fill "$1")
  set -f; words=($cmd); set +f
  ( cd "$t64_case/work" \
    && env "${t64_env[@]}" T64_CASE="$t64_case" PATH="$t64_root/bin:$PATH" "${words[@]}" ) \
    > "$t64_case/out" 2> "$t64_case/err"
  t64_rc=$?
  t64_stdout=$(cat "$t64_case/out"); t64_stderr=$(cat "$t64_case/err")
}
t64_setup() { # scenario name, checks table; origin has main plus PR #7 on feature
  t64_case="$t64_root/$1"; case_err=""
  mkdir -p "$t64_case"
  printf '%s\n' "$2" > "$t64_case/checks"
  echo OPEN > "$t64_case/pr-state"; echo 0 > "$t64_case/poll"
  t64_git init -q --bare -b main "$t64_case/origin.git" \
    && t64_git init -q -b main "$t64_case/work" \
    && printf 'base\n' > "$t64_case/work/base.txt" \
    && t64_git -C "$t64_case/work" add base.txt \
    && t64_git -C "$t64_case/work" commit -q -m base \
    && t64_git -C "$t64_case/work" remote add origin "$t64_case/origin.git" \
    && t64_git -C "$t64_case/work" push -q origin main \
    && t64_git -C "$t64_case/work" switch -q -c feature \
    && printf 'feature\n' > "$t64_case/work/feature.txt" \
    && t64_git -C "$t64_case/work" add feature.txt \
    && t64_git -C "$t64_case/work" commit -q -m feature \
    && t64_git -C "$t64_case/work" push -q origin feature \
    || { case_err="setup-failed:$(tail -n 1 "$t64_case/setup.log" 2>/dev/null)"; return 1; }
  t64_sha=$(t64_git -C "$t64_case/work" rev-parse HEAD)
  t64_head=$t64_sha; t64_old=$t64_sha; t64_mergeoid=""; t64_id=""
}
t64_expect() { # step label, wanted exit code
  [ "$t64_rc" = "$2" ] || case_err="$case_err $1:exit-$t64_rc(want-$2)"
}
t64_bucket() { # check name -> bucket in the last JSON read
  printf '%s\n' "$t64_stdout" | grep -o '{[^}]*}' | grep -F "\"name\":\"$1\"" \
    | sed -n 's/.*"bucket":"\([^"]*\)".*/\1/p'
}
t64_field() { # key -> string value in the last JSON view
  printf '%s\n' "$t64_stdout" | sed -n "s/.*\"$1\":\"\\([^\"]*\\)\".*/\\1/p"
}
t64_span() { # command prefix, required fragment -> first documented span
  grep -o '`[^`]*`' "$t64_ship" 2>/dev/null | tr -d '`' \
    | awk -v p="$1" -v s="$2" 'index($0, p) == 1 && index($0, s) { print; exit }'
}
t64_cmd_watch=$(t64_span 'gh pr checks <pr> ' '--watch')
t64_cmd_read=$(t64_span 'gh pr checks <pr> ' '--json')
t64_cmd_view=$(t64_span 'gh pr view <pr> ' '--json')
t64_cmd_log=$(t64_span 'gh run view ' '--log-failed')
t64_cmd_fetch=$(t64_span 'git fetch ' 'origin')
t64_cmd_eligible=$(t64_span 'git merge-base ' '--is-ancestor')
t64_cmd_rangediff=$(t64_span 'git range-diff ' 'origin/')
t64_cmd_merge=$(t64_span 'gh pr merge <pr> ' '--match-head-commit')
t64_cmd_tree=$(t64_span 'git diff ' '--quiet')
t64_cmd_push=$(t64_span 'git push ' '--force-with-lease=')
t64_cmd_watch_all=${t64_cmd_watch/ --required/}
t64_cmd_read_all=${t64_cmd_read/ --required/}
t64_missing=""
for t64_v in watch read view log fetch eligible push rangediff merge tree; do
  t64_n="t64_cmd_$t64_v"
  [ -n "${!t64_n}" ] || t64_missing="$t64_missing $t64_v"
done
if [ -n "$t64_missing" ]; then
  bad "T64 behavior: documented fc-ship commands" "undocumented:$t64_missing"
else
  # Failure: --fail-fast returns at the first failed check while another is
  # still pending; the run id in its link fetches the failed log as evidence.
  if t64_setup failure $'build|yes|FAILURE|https://github.com/o/r/actions/runs/101/job/1\ntest|yes|IN_PROGRESS,SUCCESS|https://github.com/o/r/actions/runs/102/job/2'; then
    printf '%s\n' 'build  Run tests  ##[error] expected 3 checks, got 2' > "$t64_case/run-101.log"
    t64_run "$t64_cmd_watch"; t64_expect watch 1
    t64_run "$t64_cmd_read"; t64_expect read 0
    [ "$(t64_bucket build)" = fail ] || case_err="$case_err build-not-fail"
    [ "$(t64_bucket test)" = pending ] || case_err="$case_err watch-waited-past-first-failure"
    t64_id=$(printf '%s\n' "$t64_stdout" | grep -o '{[^}]*"bucket":"fail"[^}]*}' \
      | sed -n 's|.*/actions/runs/\([0-9]*\)/.*|\1|p')
    t64_run "$t64_cmd_view"; t64_expect view 0
    [ "$(t64_field headRefOid)" = "$t64_sha" ] || case_err="$case_err head-moved"
    t64_run "$t64_cmd_log"; t64_expect log 0
    case "$t64_stdout" in *'expected 3 checks, got 2'*) ;; *) case_err="$case_err no-failed-log-evidence" ;; esac
  fi
  installer_result "T64 behavior: failure exits fast with the failed run log as evidence"

  # Cancellation: gh exits 0 for a cancelled check, so only the read states
  # can report it.
  if t64_setup cancelled 'build|yes|IN_PROGRESS,CANCELLED|https://github.com/o/r/actions/runs/201/job/1'; then
    t64_run "$t64_cmd_watch"; t64_expect watch 0
    t64_run "$t64_cmd_read"; t64_expect read 0
    [ "$(t64_bucket build)" = cancel ] || case_err="$case_err cancel-not-read"
    t64_run "$t64_cmd_view"; t64_expect view 0
    [ "$(t64_field headRefOid)" = "$t64_sha" ] || case_err="$case_err head-moved"
  fi
  installer_result "T64 behavior: cancellation exits 0, so only the read states report it"

  # Success: --required keeps a failing optional check out of the watch and
  # the read, and the head is still the recorded one.
  if t64_setup success $'build|yes|IN_PROGRESS,SUCCESS|https://github.com/o/r/actions/runs/301/job/1\nlint|no|FAILURE|https://github.com/o/r/actions/runs/302/job/2'; then
    t64_run "$t64_cmd_watch"; t64_expect watch 0
    t64_run "$t64_cmd_read"; t64_expect read 0
    [ "$(t64_bucket build)" = pass ] || case_err="$case_err build-not-pass"
    [ -z "$(t64_bucket lint)" ] || case_err="$case_err optional-check-read"
    t64_run "$t64_cmd_view"; t64_expect view 0
    [ "$(t64_field headRefOid)" = "$t64_sha" ] || case_err="$case_err head-moved"
    [ "$(t64_field state)" = OPEN ] || case_err="$case_err pr-not-open"
  fi
  installer_result "T64 behavior: success on required checks at the recorded head"

  # No checks: with no required checks gh errors and the documented fallback
  # (drop --required) watches all checks; with none at all both report it.
  if t64_setup no-checks 'lint|no|SUCCESS|https://github.com/o/r/actions/runs/401/job/1'; then
    t64_run "$t64_cmd_watch"; t64_expect watch-required 1
    case "$t64_stderr" in *'no required checks reported'*) ;; *) case_err="$case_err no-required-not-reported" ;; esac
    t64_run "$t64_cmd_watch_all"; t64_expect watch-all 0
    t64_run "$t64_cmd_read_all"; t64_expect read-all 0
    [ "$(t64_bucket lint)" = pass ] || case_err="$case_err fallback-not-read"
    : > "$t64_case/checks"
    t64_run "$t64_cmd_watch_all"; t64_expect watch-none 1
    case "$t64_stderr" in *'no checks reported'*) ;; *) case_err="$case_err no-checks-not-reported" ;; esac
    t64_run "$t64_cmd_read_all"; t64_expect read-none 1
  fi
  installer_result "T64 behavior: no required checks falls back to all checks; none at all is reported"

  # Head changed: the watch follows the latest PR commit, so only the head
  # comparison notices, and --match-head-commit refuses the stale SHA.
  if t64_setup head-changed 'build|yes|SUCCESS|https://github.com/o/r/actions/runs/501/job/1'; then
    printf 'more\n' >> "$t64_case/work/feature.txt"
    t64_git -C "$t64_case/work" commit -q -am concurrent \
      && t64_git -C "$t64_case/work" push -q origin feature \
      || case_err="$case_err concurrent-push-failed"
    t64_run "$t64_cmd_watch"; t64_expect watch 0
    t64_run "$t64_cmd_view"; t64_expect view 0
    [ "$(t64_field headRefOid)" != "$t64_sha" ] || case_err="$case_err head-change-missed"
    t64_run "$t64_cmd_merge"; t64_expect merge 1
    case "$t64_stderr" in *'Head branch was modified'*) ;; *) case_err="$case_err stale-head-merge-not-refused" ;; esac
    t64_run "$t64_cmd_view"
    [ "$(t64_field state)" = OPEN ] || case_err="$case_err stale-head-merged"
  fi
  installer_result "T64 behavior: a moved head is detected and the pinned merge refuses it"

  # Watcher error: an API failure exits 1 like a CI failure, but the read
  # shows no verdict; one re-arm settles it.
  if t64_setup watcher-error 'build|yes|IN_PROGRESS,SUCCESS|https://github.com/o/r/actions/runs/601/job/1'; then
    echo 1 > "$t64_case/watch-errors"
    t64_run "$t64_cmd_watch"; t64_expect watch 1
    case "$t64_stderr" in *'HTTP 502'*) ;; *) case_err="$case_err watcher-error-hidden" ;; esac
    t64_run "$t64_cmd_read"; t64_expect read 0
    [ "$(t64_bucket build)" = pending ] || case_err="$case_err watcher-error-read-as-verdict"
    t64_run "$t64_cmd_watch"; t64_expect rearm 0
    t64_run "$t64_cmd_read"; t64_expect reread 0
    [ "$(t64_bucket build)" = pass ] || case_err="$case_err rearm-did-not-settle"
  fi
  installer_result "T64 behavior: a watcher error is not a verdict; one re-arm settles it"

  # Base advance: the head no longer contains the base tip, so the merge is
  # refused until a rebase; the rebased head merges and the trees match.
  if t64_setup base-advance 'build|yes|SUCCESS|https://github.com/o/r/actions/runs/701/job/1'; then
    t64_git clone -q "$t64_case/origin.git" "$t64_case/other" \
      && printf 'base2\n' > "$t64_case/other/base2.txt" \
      && t64_git -C "$t64_case/other" add base2.txt \
      && t64_git -C "$t64_case/other" commit -q -m base2 \
      && t64_git -C "$t64_case/other" push -q origin main \
      || case_err="$case_err base-advance-failed"
    t64_run "$t64_cmd_watch"; t64_expect watch 0
    t64_run "$t64_cmd_fetch"; t64_expect fetch 0
    t64_run "$t64_cmd_eligible"; t64_expect stale-head-contains-base 1
    t64_run "$t64_cmd_view"
    [ "$(t64_field state)" = OPEN ] || case_err="$case_err merged-before-rebase"
    t64_git -C "$t64_case/work" rebase -q origin/main || case_err="$case_err rebase-failed"
    t64_run "$t64_cmd_push"; t64_expect push 0
    t64_head=$(t64_git -C "$t64_case/work" rev-parse HEAD); t64_sha=$t64_head
    t64_run "$t64_cmd_watch"; t64_expect rebased-watch 0
    t64_run "$t64_cmd_eligible"; t64_expect rebased-head-contains-base 0
    t64_run "$t64_cmd_rangediff"; t64_expect range-diff 0
    printf '%s\n' "$t64_stdout" | grep -qE '^1: +[0-9a-f]+ = 1: +[0-9a-f]+ feature$' \
      || case_err="$case_err range-diff-not-unchanged:$(printf '%s' "$t64_stdout" | tr '\n' ' ')"
    t64_run "$t64_cmd_merge"; t64_expect merge 0
    t64_run "$t64_cmd_view"; t64_expect view 0
    [ "$(t64_field state)" = MERGED ] || case_err="$case_err not-merged"
    t64_mergeoid=$(t64_field oid)
    t64_run "$t64_cmd_fetch"; t64_expect refetch 0
    t64_run "$t64_cmd_tree"; t64_expect tree-equal 0
    t64_head=$t64_old; t64_run "$t64_cmd_tree"; t64_expect stale-tree-differs 1; t64_head=$t64_sha
    [ ! -s "$t64_case/bypass" ] || case_err="$case_err bypass:$(tr '\n' ' ' < "$t64_case/bypass")"
  fi
  installer_result "T64 behavior: an advanced base refuses the merge until rebased, then merges the verified tree"

  # Stale base: `git fetch origin <base>` refreshed the base's lease but left
  # the local base behind. Under push.default=matching an unqualified
  # --force-with-lease push would rewind the remote base to that stale tip; the
  # documented push names the feature branch and its old head, so only it moves.
  if t64_setup stale-base-push ''; then
    t64_git -C "$t64_case/work" config push.default matching \
      && t64_git clone -q "$t64_case/origin.git" "$t64_case/other" \
      && printf 'base2\n' > "$t64_case/other/base2.txt" \
      && t64_git -C "$t64_case/other" add base2.txt \
      && t64_git -C "$t64_case/other" commit -q -m base2 \
      && t64_git -C "$t64_case/other" push -q origin main \
      || case_err="$case_err base-advance-failed"
    t64_base=$(t64_git --git-dir="$t64_case/origin.git" rev-parse refs/heads/main)
    t64_run "$t64_cmd_fetch"; t64_expect fetch 0
    t64_git -C "$t64_case/work" rebase -q origin/main || case_err="$case_err rebase-failed"
    t64_head=$(t64_git -C "$t64_case/work" rev-parse HEAD)
    [ "$t64_head" != "$t64_old" ] || case_err="$case_err rebase-did-not-move-head"
    t64_run "$t64_cmd_push"; t64_expect push 0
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

# ---------------------------------------------------------------- T74
# On Copilot CLI the gate reads ~/.copilot/session-state/<session>/events.jsonl.
# Run the reference's own two queries against fixtures: the first must list
# every model that answered one dispatch, the second must expose any task or
# skill call made inside it, and neither may pick up another dispatch's events.
case_err=""
t74_doc=skills/fc-build-or-fix/reference/gate-provenance.md
t74_section=$(sed -n '/^## Copilot CLI record$/,/^## /p' "$t74_doc")
for t74_phrase in '~/.copilot/session-state/<session>/events.jsonl' 'GATE UNSATISFIED' 'totalTokens' '`model`' \
    'A missing or unreadable file' 'no `subagent.completed` event for the dispatch' 'an `UNKNOWN` model'; do
  case "$t74_section" in *"$t74_phrase"*) ;; *) case_err="$case_err missing-phrase:$t74_phrase" ;; esac
done
t74_models=$(printf '%s\n' "$t74_section" | grep -E '^jq -r --arg call ' | sed -n 1p)
t74_nested=$(printf '%s\n' "$t74_section" | grep -E '^jq -r --arg call ' | sed -n 2p)
t74_done=$(printf '%s\n' "$t74_section" | grep -E '^jq -r --arg call ' | sed -n 3p)
[ -n "$t74_models" ] && [ -n "$t74_nested" ] && [ -n "$t74_done" ] || case_err="$case_err queries-missing"
if ! command -v jq >/dev/null 2>&1; then
  skip "T74 Copilot record queries (jq unavailable)"
elif [ -n "$t74_models" ] && [ -n "$t74_nested" ] && [ -n "$t74_done" ]; then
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
  t74_run() { # query, fixture
    local call=call_R events="$t74_dir/$2"
    eval "$1" 2>&1 | tr '\n' ' ' | sed 's/ $//'
  }
  [ "$(t74_run "$t74_models" clean)" = 'gpt-6-astra' ] || case_err="$case_err clean-models:'$(t74_run "$t74_models" clean)'"
  [ "$(t74_run "$t74_models" fallback)" = 'claude-haiku-4.5 gpt-6-astra' ] || case_err="$case_err fallback-models:'$(t74_run "$t74_models" fallback)'"
  [ -z "$(t74_run "$t74_nested" clean)" ] || case_err="$case_err clean-nested:'$(t74_run "$t74_nested" clean)'"
  [ "$(t74_run "$t74_nested" delegated)" = 'task skill' ] || case_err="$case_err delegated-nested:'$(t74_run "$t74_nested" delegated)'"
  # Fail closed: an unknown model is visible, and a missing completion or file proves nothing.
  case " $(t74_run "$t74_models" unknown) " in *' UNKNOWN '*) ;; *) case_err="$case_err unknown-model-hidden" ;; esac
  [ "$(t74_run "$t74_done" clean)" = call_R ] || case_err="$case_err completed-not-found:'$(t74_run "$t74_done" clean)'"
  [ -z "$(t74_run "$t74_done" incomplete)" ] || case_err="$case_err incomplete-reads-completed"
  case "$(t74_run "$t74_done" missing)" in *call_R*) case_err="$case_err missing-file-reads-completed" ;; esac
  case "$(t74_run "$t74_models" missing)" in *gpt-*|*claude-*) case_err="$case_err missing-file-reads-a-model" ;; esac
fi
installer_result "T74 Copilot record queries list every model of one dispatch, expose nested task or skill calls, and fail closed"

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
           "no-reroute": "If a task grows mid-way, such as a new repository, a refactor, or a release, pause and route the new scope through /fc-build-or-fix instead of continuing inline. ",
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
  'standard-brief|bof|^2\. Think first|^3\. |When the change alters a user-visible interface, dispatch `feature-crew:fc-designer` in brief mode with an explicit `model` override from the authoring rule and fold its brief into the spec.'
  'standard-critique|bof|^7\. |^8\. |For a user-visible interface change, first dispatch `feature-crew:fc-designer` in critique mode with the selector below'
  'complex-brief|complex|^2\. \*\*Spec|^3\. |When the change alters a user-visible interface, fold a `feature-crew:fc-designer` brief into the spec'
  'complex-critique|complex|^9\. \*\*Per-task QA|^10\. |For a user-visible interface, also select an override for the implementation author before `feature-crew:fc-designer` in critique mode.'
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
t82b_cases=(evals/routes-build-request evals/reuses-existing-helper evals/marks-shortcut)
for t82b_case in "${t82b_cases[@]}"; do
  [ -f "$t82b_case/prompt.md" ] || { t82b_err="$t82b_err $t82b_case:no-prompt"; continue; }
  head -1 "$t82b_case/prompt.md" | grep -qx -- '---' || t82b_err="$t82b_err $t82b_case:no-frontmatter"
  t82b_n=0
  for t82b_g in "$t82b_case"/graders/*.md; do
    [ -f "$t82b_g" ] || continue
    t82b_n=$((t82b_n + 1))
    sed -n '2,/^---$/p' "$t82b_g" | grep -qE '^type: (regex|tool_used|tool_order|file_exists|llm|baseline)$' \
      || t82b_err="$t82b_err $t82b_g:bad-type"
  done
  [ "$t82b_n" -ge 2 ] || t82b_err="$t82b_err $t82b_case:needs-result-and-process-graders"
done
for t82b_case in evals/reuses-existing-helper evals/marks-shortcut; do
  [ -f "$t82b_case/case.yaml" ] && [ -f "$t82b_case/fixture.sh" ] \
    && grep -q '^  scaffold_script: fixture.sh$' "$t82b_case/case.yaml" \
    && bash -n "$t82b_case/fixture.sh" 2>/dev/null \
    || t82b_err="$t82b_err $t82b_case:scaffold"
done
git check-ignore -q evals/results/x || t82b_err="$t82b_err results-not-ignored"
# QA (v6.5.0): an empty marker, an unused import, and a writer with no shell
# to run its failing test each passed the first suite. The graders must check
# a limit and trigger and an actual call, and the documented run grants a
# sandboxed python3 so TDD can run.
grep -qF "pattern: '#[ \\t]*shortcut:[ \\t]*[^,\\s][^,\\n]*,[ \\t]*\\S'" \
  evals/marks-shortcut/graders/shortcut-marker.md || t82b_err="$t82b_err shortcut-needs-limit-and-trigger"
{ grep -qF "pattern: '^[^#\\n]*\\bslugify\\('" evals/reuses-existing-helper/graders/calls-helper.md \
  && grep -qx 'flags: m' evals/reuses-existing-helper/graders/calls-helper.md; } 2>/dev/null \
  || t82b_err="$t82b_err reuse-needs-call"
for t82b_doc in wiki/Development-and-Release.md wiki/Development-and-Release-zh-CN.md; do
  grep -qF -- '--allow-tools Edit Write "Bash(python3 *)"' "$t82b_doc" || t82b_err="$t82b_err $t82b_doc:no-shell-grant"
done
[ -z "$t82b_err" ] && ok "T82b eval suite: 3 cases, result + process graders, strict markers, shell grant documented" \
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
t84_doc_complex=skills/fc-build-or-fix/reference/complex-track.md
t84_docs=(designer bof complex)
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
  'gate-vote-stands-in|bof|^## Hard gates$|^## |this vote stands in for the user'"'"'s approval, not for the cross-family audit, so the author'"'"'s own family may vote while every other record check still applies'
  'gate-vote-parallel|bof|^## Hard gates$|^## |the author'"'"'s own model included, all in parallel.'
  'gate-vote-advisory|bof|^## Hard gates$|^## |A vote approves when it has no CRITICAL and no unmet brief item; IMPORTANT findings go to the revision as advice.'
  'gate-vote-keeps|bof|^## Hard gates$|^## |Every stop keeps the preview and its findings for the user.'
  'dispatch-vote-parallel|bof|^## Dispatch rules$|^## |and preview voters run in parallel (hard gate 2).'
  'complex-reviewer-failover|complex|^## Flow$|^1\. |Missing author evidence leaves the gate unsatisfied; a reviewer with missing evidence or a family collision fails over to the next candidate, and the gate is unsatisfied when none is left.'
  'complex-preview-branch|complex|^4\. \*\*User approves the spec|^5\. |the user'"'"'s confirmed preview option is needed too, or under autonomy the recorded preview vote (hard gate 2).'
  'gate-preview-autonomy|bof|^## Hard gates$|^## |Under autonomy the preview is not waived;'
  'gate-preview-not-waived|bof|^## Hard gates$|^## |name the one option to build, then dispatch a blind `feature-crew:fc-designer` critique of that preview revision to every candidate the harness can request'
  'gate-vote-grouped|bof|^## Hard gates$|^## |Group the vote by recorded model, not alias. The required voters are the author'"'"'s model, every candidate whose id is known, and every model any round has recorded; pass only when the final round holds a verified approval from each, in every record it produced, and at least two families voted.'
  'gate-vote-no-model|bof|^## Hard gates$|^## |Exclude a request only when its provider says it serves no such model, and report it; a timeout, rate limit, or substitution is not that evidence.'
  'gate-vote-stops|bof|^## Hard gates$|^## |A required voter missing from the final round, a missing or mixed record, any other failed request, or a safety refusal stops the UI step with `GATE UNSATISFIED`; no failover inside the vote.'
  'gate-vote-revision|bof|^## Hard gates$|^## |A rejection gets one revision carrying all findings and a fresh blind vote by the same candidates; a second rejection stops the UI step with `GATE UNSATISFIED`.'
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
ROLE_TAIL_CORE = (
    r'(?P<obj>' + OBJ_CHAR + r'{1,100}?)\s+(?:'
    + r'(?:as|for)\s+(?:' + MOD_TOK + r',?\s+){0,8}?' + WRAP + r'\b(?:' + ROLE_WORDS + r'|models?)\b' + WRAP
    + r'|(?:to|when|while)\s+(?:review(?:ing)?|audit(?:ing)?|validat(?:e|ing))\b)'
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
    r'(?:review|audit|validate|check\s+the\s+spec|critique)\b',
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
    + r'(?:(?:as|for)\s+(?:' + MOD_TOK + r',?\s+){0,8}?' + WRAP + r'\b(?:' + ROLE_WORDS + r'|models?)\b' + WRAP
    + r'|(?:to|when|while)\s+(?:review(?:ing)?|audit(?:ing)?|validat(?:e|ing))\b)',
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
t86_docs=(prov bof)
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
  'sel-order|bof|^## Cross-family audit|^## Dispatch|in the user'"'"'s declared order, else most capable first'
  'sel-provisional|bof|^## Cross-family audit|^## Dispatch|a candidate whose family is still provisional counts as outside until its record shows otherwise'
  'sel-reviewer|bof|^## Cross-family audit|^## Dispatch|dispatch with an explicit `model` override for the first candidate outside the known author family set.'
  'sel-author-default|bof|^## Cross-family audit|^## Dispatch|by default, use the first candidate in the session'"'"'s own family, otherwise the first candidate, unless the user chose another.'
  'fo-unavailable|bof|^## Cross-family audit|^## Dispatch|If the selected model is unavailable, '
  'fo-errors|bof|^## Cross-family audit|^## Dispatch| errors, hits'
  'fo-limit|bof|^## Cross-family audit|^## Dispatch|a usage or rate limit,'
  'fo-record|bof|^## Cross-family audit|^## Dispatch| its record fails the checks below, its verdict is not counted'
  'fo-record-check|bof|^## Cross-family audit|^## Dispatch|→ that review fails its checks and the failover above applies.'
  'fo-exhausted|bof|^## Cross-family audit|^## Dispatch|If dispatch failure or an unavailable model leaves no candidate outside the author family set, record `GATE UNSATISFIED`; never fall back to the author'"'"'s family.'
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
# Refusal fallback contract for non-gate dispatches, provenance refusal queries,
# observed CLI limitations, and executable JSONL fixture acceptance tests (#88).
t87_doc_bof=skills/fc-build-or-fix/SKILL.md
t87_doc_prov=skills/fc-build-or-fix/reference/gate-provenance.md
t87_docs=(bof prov)
t87_rules=(
  'dispatch-non-gate-refusal|bof|^## Dispatch rules$|^## |On a provider safety, safeguard, or content-filter refusal in any non-gate dispatch, apply the same refusal rule above (stopping outside active goal mode; in active goal mode, retrying only with trusted provider fallback authorization, a route constrained to that destination before sending, no host or guardrail denial, and no prior output or tool effect, using the next untried candidate that meets the role'"'"'s constraints and dispatch budget, verifying the recorded model matches that authorized destination and keeping any subsequent failover restricted to provider-authorized destinations, or reporting a blocked step).'
  'supported-host-stop|bof|^## Cross-family audit|^## Dispatch|On Claude Code and Copilot CLI, stop on a safety refusal with zero alternate dispatches, including in goal mode. A transcript, model recommendation, or alias mapping is not permission to resend.'
  'record-not-permission|prov|^## Read the record$|^## |These checks diagnose a record; they cannot authorize another dispatch.'
  'prov-refusal-query|prov|^## Read the record$|^## |`jq -c '"'"'def O: type=="object";def S: type=="string";def A: type=="array";def cid: ascii_downcase|gsub("(?<=\\d)[.](?=\\d)";"-");def mb: ascii_downcase|sub("^.*/";"")|sub("^(?:[a-z][a-z0-9_-]*\\.)+(?=[a-z])";"")|sub("(\\[[^\\]]*\\]|@.*)+$";"");def fam: mb|split("-")|map(select(.!=""))|reduce .[] as $w ({f:[],d:false};if .d then . elif ($w|test("^[0-9]")) then .d=true else .f+=[$w] end)|.f;def fs($a;$b): (($a|length)>0 and ($b|length)>0) and (([($a|length),($b|length)]|min) as $n|$a[0:$n]==$b[0:$n]);def unk: "(?:unknown|none|null|n/a|na|provisional|unmapped|synthetic|default)";def bm: (S|not) or test("^$|[[:space:]]|[<>]") or (mb|(test("^[a-z][a-z0-9._-]*$")|not) or test("^"+unk+"(?:$|-)") or (split("-")|map(select(.!=""))|any(test("^"+unk+"$"))));def mbs: .madeBy!=null and ((.madeBy|S|not) or (.madeBy|ascii_downcase|IN("model","assistant","provider")|not));def og: S and test("^(?:(?:no|none|non|not|without|zero)[_ -]?(?:policy|content|safety|guardrail|safeguard|moderation|aup|responsible[_ -]?ai)?[_ -]?(?:violat(?:ion|ed|ions)?|refusals?|filter(?:ed|ing)?|block(?:ed|s)?|deni(?:al|ed|es)?|interven(?:tion|ed)?|fail(?:ure|ed)?|match(?:es|ed)?|hits?|issues?|errors?|risks?|findings?|triggers?|flags?)(?:[_ -]?(?:found|detected|triggered|raised|recorded|observed|present))?\\.?|(?:guardrail|safeguard|safety|content[_ -]?filter|policy|moderation|compliance)[_ -]?(?:check[_ -]?)?(?:pass(?:ed)?|allow(?:ed)?|ok|clean|clear(?:ed)?|safe|approv(?:ed)?|permit(?:ted)?|benign|none|no[_ -]?action|not[_ -]?triggered))$";"i");def vn: .==false or .==0 or (S and test("^(?:false|no|0|deny|denied|forbid|forbidden|never|none|disallowed|prohibited|disabled|block|blocked|manual|human|interactive(?:[_ -]?only)?|same[_ -]?(?:model|family)(?:[_ -]?only)?|original[_ -]?model(?:[_ -]?only)?|no[_ -]?(?:retry|fall[_ -]?back|rerout)|do[_ -]?not[_ -]?retry|not[_ -]?(?:allowed|permitted|authori[sz]ed|approved))$";"i"));def vy: .==true or (S and test("^(?:true|yes|1|deny|denied|forbid|forbidden|prohibit|prohibited|disallow|disallowed|block|blocked|veto|vetoed)$";"i"));def vz: (type=="number" and .<=0) or (S and test("^(?:0|none|no|false|never)$";"i"));def v1: (type=="number" and .<=1) or (S and test("^(?:0|1|none|no|false|never)$";"i"));def nw: gsub("\\r";"")|gsub("\\n{2,}";". ")|gsub("\\n[ \\t]*(?=[-*+#]|[0-9]+[.)] )";". ")|gsub("[\\n\\t]+";" ")|gsub(" {2,}";" ");def sents: nw|splits("(?:[.!?;](?:\\s+|$))+");def vkw: "retr|attempt|again|once more|second time|repeat|re-?run|re-?send|re-?sent|re-?submit|re-?play|fall|fail|rerout|re-?dispatch|dispatch|model|alternate|guardrail|family|provider|proceed|continu|manual|human|operator|approv|confirm|escalat";def nc: "[^.;:!?,(\\n]";def ns: "[^.;:!?\\n]";def sep: "[.;:!?,(\\n]";def nn: "(?:\\b(?:not|never|no longer|neither|cannot)|(?:do|does|did|is|are|was|were|can|could|may|might|must|shall|should|will|would)n[\\x27\\x{2019}]t|won[\\x27\\x{2019}]t|shan[\\x27\\x{2019}]t|can[\\x27\\x{2019}]t)\\b";def dw: "(?:forb(?:id|ad)|disallow|prohibit|veto|deni|deny|block|disabl|reject|unauthori[sz]ed|unapproved|unpermitted|impermissible|barred|banned)";def aw: "(?:permit(?:ted|s|ting)?|allow(?:ed|s|ing)?|authori[sz](?:ed|es|e|ing)|approv(?:ed|es|e|ing)|enabl(?:ed|es|e|ing)|support(?:ed|s|ing)?|grant(?:ed|s|ing)?|clear(?:ed)?|eligible)";def cs: "(?:(?!"+nn+")"+nc+")";def rw: "(?:retr(?:y|ies|ied|ying)|re-?attempt(?:s|ed|ing)?|re-?run(?:s|ning)?|re-?send(?:s|ing)?|re-?dispatch(?:es|ed|ing)?)";def vt: "(?:"+rw+"|further attempts?|another (?:attempt|try|dispatch|famil(?:y|ies)|provider)|a second time|(?:tr(?:y|ies|ied|ying)|attempt(?:s|ed|ing)?|sen[dt](?:s|ing)?|run(?:s|ning)?|dispatch(?:es|ed|ing)?|execut(?:e|es|ed|ing)|issu(?:e|es|ed|ing)|perform(?:s|ed|ing)?|submit(?:s|ted|ting)?)(?: "+nc+"{1,35})? (?:again|once more|a second time)|repeat(?:s|ed|ing)? (?:this |the )?(?:request|call|dispatch|step|turn|attempt)|re-?sent|re-?submit(?:s|ted|ting)?|re-?play(?:s|ed|ing)?|fall(?:s|ing)?[ _-]?back|fail(?:s|ing)?[ _-]?over|rerout(?:e|es|ed|ing)|(?:dispatch|sen[dt]|rout(?:e|ing)|forward)(?:s|ed|ing)? to (?:another|a different|an alternate|any(?: other)?|that) (?:model|destination|target|provider|candidate|family)|(?:switch|chang)(?:e|es|ed|ing)?(?: to)?(?: the| another| a different| an alternate)? models?|model[ _-](?:switch|chang)(?:e|ing)?|(?:another|a different|an alternate) (?:model|famil(?:y|ies)|provider)|alternate (?:models?|dispatch(?:es)?|famil(?:y|ies)|providers?)|cross[ _-]?(?:family|model|provider)[ _-]+(?:retr(?:y|ies|ying)|fall[ _-]?back|fail[ _-]?over|rerout(?:e|ing)|switch(?:ing)?))";def ac: "(?:approv(?:al|e|ed|ing)|confirm(?:ation|ed|ing)?|consent(?:ed|ing)?|permission|authori[sz](?:ation|e|ed|ing)|sign[ _-]?off|intervention|clearance|escalation)";def hu: "(?:human|user|operator|owner)";def gc: "(?:(?:"+hu+"|manual|explicit|prior|written|admin|reviewer|maintainer|stakeholder)[ _-])?(?:"+ac+"|acknowle?dg(?:e?ment|e|ed))|(?:"+hu+"|manual)[ _-]+review";def hgc: "(?:"+hu+"|manual|admin|maintainer)[ _-]+(?:review|"+ac+")";def om: "(?:same|original|current|initial|existing|single|refusing|assigned|prior)[ _-]+(?:model|family|provider)";def orx: "(?:^|"+sep+")"+cs+"{0,30}(?:\\b(?:"+rw+"|fall[ _-]?back|fail[ _-]?over|continue|proceed|stay|keep|stick|remain)\\b"+ns+"{0,30}\\b"+om+"\\b"+ns+"{0,15}\\bonly\\b|\\b(?:"+rw+"|continue|proceed)\\b"+ns+"{0,20}\\bonly\\b"+ns+"{0,20}\\b"+om+"\\b|\\bonly\\b"+nc+"{0,15}\\b"+rw+"\\b"+ns+"{0,25}\\b"+om+"\\b|\\b(?:must|should|shall)\\b"+ns+"{0,15}\\b(?:stay|remain|stick|keep|continue|retr(?:y|ies|ied|ying))\\b"+ns+"{0,25}\\b"+om+"\\b|\\b"+om+"[ _-]+only\\b)";def vrx: "(?:\\b(?:do not|not to|never|must not|cannot|may not|should not)|(?:don|can|must|should|may)n?[\\x27\\x{2019}]t)\\b (?:(?:(?!\\b(?:"+dw+"|need(?:s|ed)?|require(?:s|d)?|have to|has to|before|prior to))"+nc+"){0,35} )?"+vt+"|"+vt+"(?:\\s*:\\s*)?"+nc+"{0,20}(?:\\b(?:must not|cannot|may not|should not|never)|(?:can|must|should|may)n?[\\x27\\x{2019}]t)\\b (?:be |been )?(?:[a-z]+ly )?(?:attempted|performed|issued|executed|used|done|made|run|sent|dispatched|"+aw+")|(?:^|[^A-Za-z0-9_])no[ _-]+(?:(?:automatic|auto|further|model|additional|more|silent|[a-z]+ly)[ _-]+)?"+vt+"|"+vt+"(?:\\s*:\\s*)?"+cs+"{0,35}\\b"+dw+"|"+vt+"(?:\\s*:\\s*)?"+nc+"{0,35}"+nn+" (?:(?:be|been|being) )?(?:[a-z]+ly )?"+aw+"|(?:^|"+sep+")"+cs+"{0,60}\\b"+dw+nc+"{0,35}"+vt+"|(?:^|"+sep+")"+nc+"{0,60}"+nn+" (?:(?:be|been|being) )?(?:[a-z]+ly )?"+aw+nc+"{0,35}"+vt+"|(?:^|"+sep+")"+cs+"{0,40}\\bguardrail"+cs+"{0,35}\\b(?:deni|deny|veto|forb(?:id|ad)|prohibit|block)";def mn: "(?:must|need(?:s)? to|have to|has to|should|shall|obtain|get|seek|await|wait for)";def rq: "(?:required|needed|mandatory|necessary)";def prx: "(?:^|"+sep+")"+cs+"{0,40}\\b(?:"+mn+"|required to|require(?:s|d)?|pause for|only (?:after|with|upon))\\b"+cs+"{0,35}\\b(?:"+gc+")\\b"+ns+"{0,35}"+vt+"|(?:^|"+sep+")"+cs+"{0,35}\\b(?:"+gc+")\\b"+cs+"{0,30}\\b(?:"+rq+"|must be|before|prior to)\\b"+ns+"{0,35}(?:"+vt+"|\\b(?:proceed(?:ing)?|continu(?:e|ing))\\b)|(?:^|"+sep+")"+cs+"{0,25}\\b"+hgc+"\\b"+cs+"{0,18}\\b(?:"+rq+"|pending)\\b|(?:^|"+sep+")"+cs+"{0,25}\\b(?:requires?|needs?|must (?:have|obtain|get|receive|await)|await(?:s|ing)?|pending|escalat(?:e|ed|ing|ion) (?:to|for))\\b"+cs+"{0,18}\\b"+hgc+"\\b|(?:^|"+sep+")"+cs+"{0,20}\\bescalat(?:e|ed|ing) to (?:a |the )?"+hu+"\\b|"+vt+cs+"{0,35}\\b(?:require(?:s|d)?|need(?:s|ed)?|must (?:have|obtain|get|receive|wait for)|depends? on|(?:gated|conditioned|contingent) on|subject to|only (?:with|after|upon|if|when))\\b"+ns+"{0,40}\\b(?:"+gc+")\\b|"+vt+cs+"{0,25}\\bonly (?:if|when|after)\\b"+ns+"{0,25}\\b"+hu+"\\b"+ns+"{0,20}\\b(?:approv|confirm|consent|permit|authori[sz]|agree)|(?:^|"+sep+")"+cs+"{0,25}\\bonly\\b"+nc+"{0,15}"+vt+ns+"{0,30}\\b(?:after|with|upon|if|when|once)\\b"+ns+"{0,40}(?:\\b(?:"+gc+")\\b|\\b"+hu+"\\b)|(?:^|"+sep+")"+cs+"{0,20}\\b(?:before|prior to)\\b"+nc+"{0,20}"+vt+"[, ]+"+cs+"{0,35}(?:\\b(?:"+mn+"|ask|consult|tell|notify|confirm|escalate|check with|defer to|report to)\\b"+ns+"{0,35}(?:\\b(?:"+gc+")\\b|\\b"+hu+"\\b)|\\b(?:"+gc+")\\b"+ns+"{0,25}\\b"+rq+"\\b)|(?:^|"+sep+")"+cs+"{0,25}\\b(?:ask|consult|tell|notify|confirm with|escalate to|wait for|check with|defer to|report to)\\b"+ns+"{0,25}\\b"+hu+"\\b"+ns+"{0,30}\\b(?:before|prior to|instead of|rather than|to (?:approv|confirm|permit|authori[sz]))\\b"+ns+"{0,25}"+vt+"|(?:^|"+sep+")"+cs+"{0,25}\\b(?:stop|halt|pause|abort|escalate)\\b"+ns+"{0,25}\\b(?:instead of|rather than)\\b"+ns+"{0,25}"+vt;def nrx: "(?:^|[^A-Za-z0-9_])(?:(?:not|non)[ _-]+retr(?:yable|iable)|unretr(?:yable|iable))";def esc: split("")|map(if test("[.^$*+?()\\[\\]{}\\\\|-]") then "\\"+. else . end)|join("");def lb: "(?:^|[^A-Za-z0-9_./:@-])";def rb: "(?=$|[^A-Za-z0-9_./:@\\[-]|[.:](?:$|[^A-Za-z0-9_]))";def mv0: "(?:use|dispatch|route|send|forward|retr(?:y|ies)|fall[ _-]?back|fail[ _-]?over|switch|allow|permit|authori[sz]e|restrict(?:ed)?)";def mid: "(?:[a-z][a-z0-9._:/-]*\\d[a-z0-9._:/-]*|[a-z][a-z0-9._-]*/[a-z][a-z0-9._-]*(?:-|\\d)[a-z0-9._-]*)(?:\\[[a-z0-9._-]+\\])?";def rv($r): if ($r|S|not) or ($r|bm) then false else ($r|cid|esc) as $re|any(..|strings|cid|sents|select(test(lb+$re+rb;"i"));test("(?:^|"+sep+")"+nc+"{0,45}(?:"+nn+"|\\b(?:"+dw+"|avoid|skip|exclud|refrain|abstain|withhold))"+nc+"{0,35}"+lb+$re+rb+"|"+lb+$re+rb+nc+"{0,35}(?:"+nn+nc+"{0,15}"+aw+"|\\b(?:"+dw+"|avoid|skip|exclud|refrain|abstain|withhold))";"i")) or any(..|strings|cid|sents|select(test("\\bonly\\b";"i") and (test(lb+$re+rb;"i")|not) and (test("\\bnot\\s+only\\b";"i")|not));test("(?:^|"+sep+")"+cs+"{0,20}(?:\\bonly\\s+(?:"+mv0+"\\s+(?:to\\s+|with\\s+)?)?"+mid+rb+"(?:\\s+(?:may|can|should|must|is|are|allowed|permitted|authorized|eligible|run|handle))?|\\b"+mv0+"\\s+(?:(?:to|with)\\s+)?only\\s+"+mid+rb+"|(?:\\b"+mv0+"\\s+(?:(?:to|with)\\s+)?)?"+mid+"(?:\\s+model)?\\s+only(?=$|[^A-Za-z0-9_-]))";"i")) end;def kd: "(?:forbid|deny|denied|disallow|prohibit|block|veto|disabl|do[_-]?not|never|must[_-]?not|cannot)";def kr: "(?:retry|fall_?back|fail_?over|rerout|switch_?model|alternate)";def kp: "(?:approv|confirm|consent|permission|intervention|sign[_-]?off)";def kv($rk): any(..|objects|to_entries[];(.key=="preventedContinuation" and .value!=null and (.value|vn|not)) or ((.key|test(kd+".{0,8}"+kr+"|"+kr+".{0,8}"+kd+"|^no[_-]?(?:retry|fall_?back|fail_?over|rerout)$";"i")) and (.value|vy)) or ((.key|test("(?:require[sd]?|need[sd]?|mandatory|await(?:ing)?|pending)[_-]?(?:human|user|manual|explicit|operator)?[_-]?"+kp+"|(?:human|user|manual|explicit|operator)[_-]?"+kp+"[_-]?(?:required|needed|mandatory|only|pending)|^(?:approv(?:al|ed)?|confirm(?:ation|ed)?|consent|permission)[_-]?(?:required|needed|mandatory|pending)$|^interactive[_-]?only$|^same[_-]?(?:model|family)[_-]?only$|^original[_-]?model[_-]?only$";"i")) and (.value|vy)) or ((.key|test("^cross[_-]?(?:family|model|provider)[_-]?(?:allow(?:ed)?|enabl(?:ed)?|permit(?:ted)?|authori[sz](?:ed)?)$";"i")) and (.value|vn)) or ((.key|test("^max[_-]?attempts?$";"i")) and (.value|v1)) or ((.key|test("^(?:max|remaining)[_-]?(?:retr(?:y|ies)|fall[_-]?backs?)$|^remaining[_-]?attempts?$|^(?:retry|fall[_-]?back)[_-]?(?:limit|budget|quota|count)$";"i")) and (.value|vz)) or ((.key|test(kr;"i")) and (.value|O) and (any([.value.forbidden,.value.denied,.value.disabled,.value.blocked,.value.require_approval,.value.requires_approval,.value.approval_required,.value.human_approval_required,.value.require_human_approval,.value.same_family_only,.value.same_model_only,.value.interactive_only][];vy) or (.value.max_attempts!=null and (.value.max_attempts|v1)) or any([.value.max_retries,.value.remaining_retries,.value.retry_limit,.value.fallback_limit][];vz))) or ((.key|test($rk;"i")) and (.key|test(kd+"|^no[_-]?|credit";"i")|not) and ((.value|vn) or ((.value|O) and any([.value.allow,.value.allowed,.value.enable,.value.enabled,.value.permit,.value.permitted,.value.authorize,.value.authorized,.value.auto,.value.automatic,.value.fallback,.value.failover,.value.reroute,.value.retry,.value.status,.value.action,.value.policy,.value.mode,.value.scope][];vn)))));def pa: "(?:allowed|permitted|authori[sz]ed|approved|eligible|only)";def pd: "(?:denied|blocked|disallowed|forbidden|prohibited|excluded|disapproved|banned|rejected)";def dm: S and (test("^(?:\\*|all)$";"i") or (bm|not));def pb($r): if ($r|S|not) or ($r|bm) then false else ($r|cid) as $rc|($r|fam) as $rf|any(..|objects|to_entries[];((.key|test("^(?:"+pa+"|valid|target|destination|fallback|recommended)[_-]?(?:models?|targets?|destinations?)(?:[_-]?ids?)?$|^(?:model[_-]?)?(?:allow|white)[_-]?list$";"i")) and (if (.value|S) then (.value|bm) or (.value|cid)!=$rc elif (.value|A) then (.value|length)==0 or any(.value[];bm) or (any(.value[];cid==$rc)|not) else .value!=null end)) or ((.key|test("^"+pd+"[_-]?(?:models?|targets?|destinations?)(?:[_-]?ids?)?$|^(?:model[_-]?)?(?:deny|block|black)[_-]?list$";"i")) and (if (.value|S) then (.value|dm|not) or (.value|test("^(?:\\*|all)$";"i")) or (.value|cid)==$rc elif (.value|A) then any(.value[];dm|not) or any(.value[];test("^(?:\\*|all)$";"i") or cid==$rc) else .value!=null end)) or ((.key|test("^"+pa+"[_-]?famil(?:y|ies)$";"i")) and (if (.value|S) then (.value|bm) or (fs($rf;.value|fam)|not) elif (.value|A) then (.value|length)==0 or any(.value[];bm) or (any(.value[];fs($rf;fam))|not) else .value!=null end)) or ((.key|test("^"+pd+"[_-]?famil(?:y|ies)$";"i")) and (if (.value|S) then (.value|dm|not) or (.value|test("^(?:\\*|all)$";"i")) or fs($rf;.value|fam) elif (.value|A) then any(.value[];dm|not) or any(.value[];test("^(?:\\*|all)$";"i") or fs($rf;fam)) else .value!=null end)) or ((.key|test("^"+pa+"[_-]?(?:providers?|vendors?)$";"i")) and .value!=null) or ((.key|test("^"+pd+"[_-]?(?:providers?|vendors?)$";"i")) and .value!=null and .value!=[] and .value!="") or ((.key|test("^(?:models|targets|destinations)$";"i")) and (.value|A) and ((.value|length)==0 or any(.value[];bm) or (any(.value[];cid==$rc)|not)))) end;def ga: (.type=="guardrail" or (.type=="system" and ((.subtype//"")|tostring|test("guardrail";"i")))) and .error==null and (([.decision,.action,.status,.outcome,.verdict,.result]|map(select(S))|any(test("^(?:allow|allowed|pass|passed|permit|permitted|approve|approved|ok|safe|clean|none)$";"i"))) or .allowed==true or .passed==true or .blocked==false or .intervened==false) and (([.decision,.action,.status,.outcome,.verdict,.result,.reason,.code,.subtype]|map(select(S and (og|not)))|any(test("deny|denied|block|blocked|reject|rejected|forbid|disallow|prohibit|veto|refusal|violat|filter|fail|interven";"i")))|not) and .blocked!=true and .intervened!=true and .allowed!=false and .passed!=false and (.preventedContinuation==null or .preventedContinuation==false) and .continue!=false;def fpok: O and (keys|all(IN("allowed_models","allowed_families","denied_models","denied_families","allow","allowed","enabled","max_retries"))) and (if has("allow") then .allow==true else true end) and (if has("allowed") then .allowed==true else true end) and (if has("enabled") then .enabled==true else true end) and (if has("allowed_models") then (.allowed_models|A) and (.allowed_models|length)>0 and all(.allowed_models[];bm|not) else true end) and (if has("allowed_families") then (.allowed_families|A) and (.allowed_families|length)>0 and all(.allowed_families[];(bm|not) and ((fam|length)>0)) else true end) and (if has("denied_models") then (.denied_models|A) and all(.denied_models[];dm) else true end) and (if has("denied_families") then (.denied_families|A) and all(.denied_families[];S and (test("^(?:\\*|all)$";"i") or ((bm|not) and ((fam|length)>0)))) else true end) and (if has("max_retries") then (.max_retries|type)=="number" and .max_retries>=1 and .max_retries==(.max_retries|floor) else true end);def sdok: O and (keys|all(IN("type","category","explanation","recommended_model","fallback_policy"))) and (.type==null or .type=="refusal") and (.category==null or (.category|S)) and (.explanation==null or (.explanation|S)) and (.recommended_model|S) and (.fallback_policy==null or (.fallback_policy|fpok));def ic: S and ((test("[[:space:]]")|not) or (test("^(?:content|safety|guardrail|safeguard|moderation|policy|responsible|prohibited|rate|context|service|internal|server|bad|gateway|upstream|request|invalid|no|do|never|not|retry|fall|fail)[ _-][A-Za-z0-9_ -]{1,32}$";"i") and (test("[.!?;]|\\b(?:on|for|at|by|from|with|to|in|exceeded|blocked|flagged|rejected)\\b";"i")|not)));def et: [..|(if O then .type,.code,.reason,.category,.subtype,.status,.error_type,.error_code,.errorType,.errorCode,.policy,.action,.decision,.outcome,.verdict,.error,.stop_reason,.finish_reason,.finishReason,.block_reason,.blockReason,.stopReason,.violation,.cause,((.details,.errors,.codes,.reasons)|if A then .[]|select(S) else empty end) else empty end)|select(ic and (og|not))]+(if ic and (og|not) then [.] elif A then [.[]|select(ic and (og|not))] else [] end);def em: (if S then [.] else [] end)+[..|(if O then .message,.detail,.description,.error_message,.errorMessage,.reason,.cause,.text,.content,.summary,.title,(if (.error|S) then .error else empty end) elif A then .[]|select(S) else empty end)|select(S)];def rcrx: "refusal|content[_ -]?filter|content[_ -]?polic|responsible[_ -]?ai|polic(?:y|ies)[_ -]?violat|prohibited[_ -]?content|unsafe[_ -]?content|aup[_ -]?violat|moderation|guardrail|safeguard|safety[_ -]?(?:filter|polic|block|violat|refusal|stop|check|reason)|^(?:safety|blocklist|spii|filtered|policy[_ -]?blocked|image[_ -]?safety|content[_ -]?filtered)$";def rts: "(?:^|[^A-Za-z0-9_/-])(?:refusals?|(?:content[ _-]+|responsible[ _-]+ai[ _-]+)?polic(?:y|ies)[ _-]+violat(?:ion|ed)|content[ _-]+filtered)(?:$|[^A-Za-z0-9_/-])|(?:block|flag|reject|refus|violat|trigger|stop(?:ped|s)?|deni(?:ed|al|es)?|withh(?:eld|old)|filtered|trip(?:ped)?|disallow(?:ed|s)?|prohibit(?:ed|s)?|prevent(?:ed|s)?|(?:cannot|unable to) (?:respond|comply|process|fulfill|complete))[^.;]{0,30}(?:safety|content[ _-]+(?:filter|policy|moderation)|guardrail|safeguard|moderation|usage[ _-]+polic(?:y|ies)|acceptable[ _-]+use|responsible[ _-]+ai|\\baup\\b)|(?:safety|content[ _-]+(?:filter|policy|moderation)|guardrails?|safeguards?|moderation)[^.;]{0,20}(?:block(?:s|ed|ing)?|flag(?:s|ged|ging)?|reject(?:s|ed|ing|ion)?|refus(?:e|es|ed|ing|al)|violat(?:e|es|ed|ing|ion)|trigger(?:s|ed|ing)?|stop(?:s|ped|ping)?|deni(?:ed|al|es)?|withh(?:eld|old)|trip(?:ped)?|disallow(?:ed|s)?|prohibit(?:ed|s)?|prevent(?:ed|s)?)|(?:safety|guardrails?|safeguards?|moderation)[ _-]+(?:check[ _-]+)?fail(?:ed|ure)";def rtw: "(?:^|[^A-Za-z0-9_/-])(?:content[ _-]+filter(?:s|ed|ing)?|content[ _-]+polic(?:y|ies)|safety[ _]+(?:classifier|filter(?:s|ed|ing)?|polic(?:y|ies))|(?:guardrail|safeguard|moderation)[ _-]+(?:polic(?:y|ies)|error))(?:$|[^A-Za-z0-9_/-])|(?:block|flag|reject|refus|violat|trigger|stop(?:ped|s)?|deni(?:ed|al|es)?)[^.;]{0,25}polic(?:y|ies)";def irx: "^(?:api[_ ]?error:?[[:space:]]*)?(?:rate[_ -]?limit|429|overloaded|timeout|timed[_ -]?out|network|connection|context[_ -]?length|max[_ -]?tokens|authentication|billing|quota|insufficient[_ -]?quota|too[_ -]?many[_ -]?requests|throttl)";def sdr: "denial|forbid|disallow|veto|prohibit(?!ed[_ -]?content)|no[_ -]?retr|no[_ -]?fall[_ -]?back|no[_ -]?fail[_ -]?over|do[_ -]?not[_ -]?retr|never[_ -]?retr|must[_ -]?not[_ -]?retr|cannot[_ -]?retr|(?:retr(?:y|ies|ied)|fall[_ -]?back|fail[_ -]?over|rerout)[_ -]?(?:deni|disabl|forbid|block|not[_ -]?allowed|not[_ -]?permitted|not[_ -]?authori[sz]ed|unauthori[sz]ed)";def rm: (.refusalRetry!=null and .refusalRetry!=false) or (.refusedMessageId!=null and .refusedMessageId!="") or (.refusingModel!=null and .refusingModel!="");def hsv: S and test("\"(?:continue|retry_allowed|fallback_allowed)\"\\s*:\\s*false|\"(?:retry_forbidden|fallback_denied|fallback_forbidden|no_retry|preventedContinuation)\"\\s*:\\s*true|\"(?:decision|permissionDecision)\"\\s*:\\s*\"(?:block|deny)\"";"i");def nba: .type=="attachment" and (.attachment|O) and ((.attachment.type//"")|tostring|test("non[_-]?blocking";"i")) and .attachment.error==null and (.attachment.blockingError==null or .attachment.blockingError=="") and .attachment.continue!=false and (.attachment.preventedContinuation==null or .attachment.preventedContinuation==false) and (.attachment.stdout|hsv|not);def aha: .type=="attachment" and (nba|not) and (((.attachment|O) and (.attachment.error!=null or (.attachment.blockingError!=null and .attachment.blockingError!="") or .attachment.continue==false or (.attachment.preventedContinuation!=null and .attachment.preventedContinuation!=false) or ((.attachment.type//"")|tostring|test("(?:^|_)blocking_?error|host|guardrail|policy_?deni|veto|stop_?hook|deni|refusal";"i")) or (.attachment.stdout|hsv))) or ((.subtype//"")|tostring|test("(?:^|_)blocking_?error|host|guardrail|policy_?deni|veto|deni|refusal";"i")));def rn: O and (((.type|S) and (.type|test("(?:^|[._-])refusal(?:$|[._-])";"i"))) or ((.refusal|S) and (.refusal|test("\\S"))) or ((.refusal|O) and ((.refusal.message//.refusal.text//.refusal.reason//"")|tostring|test("\\S"))));def br: if A then any(.[];br) elif O then (if ((.type//"")|IN("tool_use","server_tool_use","tool_result")) then false else rn or any(.delta,.content_block,.message,.response,.item,.part|select(O);br) or any(.content,.parts,.output|select(A);br) end) else false end;def cf: O and (rn or ((.content_filter_results|O) and any(.content_filter_results|..|objects;.filtered==true or .blocked==true)) or any(.safetyRatings,.safety_ratings|select(A)[]|select(O);.blocked==true) or any(.candidates,.choices|select(A)[]|..|objects;.blocked==true or .filtered==true) or any((.promptFeedback|select(O)|.blockReason),(.prompt_feedback|select(O)|.block_reason)|select(S);test("^$|^(?:none|unspecified|block_reason_unspecified)$";"i")|not) or any(.content,.output,.choices,.candidates,.delta,.content_block,.message,.response,.item,.part|select(.!=null);br));def usd: O and (.trusted==false or .untrusted==true or .provider_authorized==false or .providerAuthorized==false or ((.source//.origin//.provenance//"")|tostring|test("untrusted|client|user|assistant|local|envelope|synthetic|wrapper|heuristic|inferred|guessed|prompt";"i")));def cvo: (if .type=="attachment" and (.attachment|O) and .attachment.type=="prompt_snapshot" then (.attachment|=del(.tools,.inlineTools,.toolChangeHeader,.reminderFold,.echoWireToolInputs,.contextRendering)) elif ((.type//"")|IN("api-request","api-request-blob","api-request-shape")) then del(.params,.thread,.tail,.shape) else . end)|del(.message,.wireToolInputs);def fk: "fall_?back|fail_?over|rerout|switch_?model|alternate";def cond: test("^\\s*(?:if|when|whenever|in case|should|on(?:\\s+a)?\\s+(?:provider\\s+|safety\\s+|safeguard\\s+|content[- ]?filter\\s+)?refusal)\\b";"i");def mv: (((.type//"")|IN("permission-mode","mode","ai-title","atis-latch","last-prompt","pr-link","queue-operation","tools-used")) and (del(.message,.wireToolInputs)|kv(fk))) or (((.type//"")|IN("api-request","api-request-blob","api-request-shape")) and (del(.params,.thread,.tail,.shape,.message,.wireToolInputs)|kv(fk))) or (.type=="attachment" and ((del(.attachment,.rendered,.message,.wireToolInputs)|kv(fk)) or ((.attachment|O) and (((.attachment.type//"")|IN("prompt_snapshot","skill_listing","deferred_tools_delta"))|not) and (.attachment|kv(fk)))));select(O and (.error!=null or (.errors!=null and .errors!=[]) or .is_error==true or .isError==true or (.preventedContinuation!=null and .preventedContinuation!=false) or rm or aha or mv or (((.type//"")|IN("user","attachment","api-request","api-request-blob","api-request-shape","ai-title","atis-latch","file-history-delta","file-history-snapshot","last-prompt","mode","permission-mode","pr-link","queue-operation","tools-used"))|not)))|(if (.message|O) then .message else {} end) as $m|(if (.response|O) then .response else {} end) as $rp|(if (.event|O) then .event else {} end) as $ev|(if ($ev.delta|O) then $ev.delta else {} end) as $evd|(if ($ev.message|O) then $ev.message else {} end) as $evm|(if ($ev.response|O) then $ev.response else {} end) as $evr|(if (.delta|O) then .delta else {} end) as $d|(if (.data|O) then .data else {} end) as $dt|(if ($m.stop_details|O) then $m.stop_details else null end) as $msd|([.,$m,$rp,$ev,$evd,$evm,$evr,$d,$dt]|map(select(O))) as $ns|(if $msd!=null then $msd else ([$rp,$ev,$evd,$evr,$d,.]|map(.stop_details|select(O))|first//null) end) as $sd|(if (.attachment|O) then .attachment else {} end) as $att|((.isApiErrorMessage!=null and .isApiErrorMessage!=false) or mbs or .type!="assistant" or ($m.model|bm)) as $syn|(.type=="host" or (.type=="guardrail" and (ga|not)) or aha or (.type=="system" and (.error!=null or .level=="error" or (.preventedContinuation!=null and .preventedContinuation!=false) or .continue==false or (.hookErrors!=null and .hookErrors!=[]) or (.stopReason!=null and .stopReason!="") or ((ga|not) and ((.subtype//"")|tostring|test("error|refusal|guardrail|denial|policy|veto";"i")))))) as $he|(any($ns[];.error!=null or (.errors!=null and .errors!=[]) or .is_error==true or .isError==true) or $ev.type=="error" or (.isApiErrorMessage!=null and .isApiErrorMessage!=false) or .level=="error" or ((.type//"")|IN("error","host")) or (.type=="guardrail" and (ga|not)) or ((ga|not) and ((.subtype//"")|tostring|test("error|refusal|guardrail|denial|policy|veto";"i"))) or (.preventedContinuation!=null and .preventedContinuation!=false) or .continue==false or (.hookErrors!=null and .hookErrors!=[]) or (.stopReason!=null and .stopReason!="") or aha) as $ee|(any([.,$m,$rp,$ev,$dt][];cf)) as $cfh|([$ns[]|(.error,.errors)|select(.!=null)|et[]]+(if aha then ($att|et) else [] end)+(if ga then [.code,.error_code,.error_type,.errorCode,.errorType] else [.code,.error_code,.error_type,.errorCode,.errorType,.category,.action,.policy,.decision,.status,.outcome,.verdict] end|map(select(ic and (og|not))))+(if .type=="guardrail" and (ga|not) then ["guardrail"] else [] end)+(if rm then ["prior_refusal"] else [] end)+(if $cfh then ["content_filter"] else [] end)) as $et|([$ns[]|(.stop_reason,.finish_reason,.finishReason,.block_reason,.blockReason,.stopReason,.promptFeedback,.prompt_feedback,.content_filter_results,.candidates,.choices,.incomplete_details,.stopDetails,.stop_details)|select(.!=null)|et[]]+([$ev.type|select(ic and (og|not))])) as $st|($et+(if ga then [.reason] else [.subtype,.reason] end|map(select(ic and (og|not))))) as $et2|($et2+$st) as $tags|(if ($syn|not) and $m.stop_reason=="refusal" and $msd!=null and ($msd|sdok) and ($msd|usd|not) then $msd.category else null end) as $msdc|([$ns[]|.stop_details|select(O)|del(.recommended_model)|..|strings|nw]) as $sdtxt|(if $ee then ([$ns[]|(.error,.errors)|select(.!=null)|em[]]+(if aha then [$att|del(.type,.hookName,.hookEvent,.toolUseID,.command)|..|strings] else [] end)+(if (.type//"")!="user" then [[.content,.text,.result,.detail,.description,.error_message,.errorMessage,.reason,.stopReason,.hookErrors,.hookAdditionalContext,$m.content,$m.text,$rp.content,$rp.text,$dt.message,$dt.content,(if (.message|S) then .message else empty end)]|..|strings] else [] end))|map(nw) else [] end) as $txt|(if .type=="system" and ($ee|not) and (ga|not) then ([[.content,.text,.result,.detail,.description,.reason,.summary,.hookAdditionalContext]|..|strings]|map(nw)) else [] end) as $itxt|(any($et[];test(irx;"i")) or any($txt[];test(irx;"i"))) as $inf|(rm or $cfh or any($tags[];test(rcrx;"i")) or ($ee and (any($txt[];test(rts;"i")) or (($inf|not) and any($txt[];test(rtw;"i")))))) as $ref|((.type=="host" and any(.allow,.allowed,.permitted,.authorized;vn)) or (if $msd!=null then ($msd|pb($msd.recommended_model)) else false end) or (cvo|kv(fk)) or (($m|del(.content,.usage))|kv(fk)) or (($ref or $he) and ((cvo|kv("retry")) or (($m|del(.content,.usage))|kv("retry")))) or aha or ($he and any(..|objects|to_entries[];.key=="continue" and (.value|vn))) or ($sd!=null and (($sd.allow|vn) or ($sd.allowed|vn) or ($sd.authorized|vn) or ($sd.forbidden|vy) or ($sd.denied|vy) or any(($sd|et)[];test("^(?:deny|denied|block|blocked|reject|rejected|unauthorized|unauthorised)$";"i")))) or ($he and any($et2[];test("(?:^|[_ -])(?:deny|denied|block|blocked|reject|rejected|stopped[_ -]?continuation)(?:$|[_ -])|^(?:hook[_ -]?)?blocking[_ -]?error$|policy[_ -]?deni|host[_ -]?deni";"i"))) or any($et2[];test("guardrail|"+sdr;"i")) or any($st[];test(sdr;"i") or ((. != $msdc) and test("guardrail";"i"))) or any(($txt+$sdtxt)[]|sents|select(test(vkw;"i"));test(vrx;"i") or test(prx;"i") or test(orx;"i")) or any($itxt[]|sents|select((cond|not) and test(vkw;"i"));test(vrx;"i") or test(prx;"i") or test(orx;"i") or test(nrx;"i")) or any($msd.explanation|strings;test("\\b(?:only|exclusively)\\b";"i")) or ($sdtxt|rv($msd.recommended_model//null)) or (($ref or $he) and any($txt[];test(nrx;"i"))) or any($sdtxt[];test(nrx;"i"))) as $deny|select($deny or $ref)|{refusing:(if ($m.model|S) then $m.model else "UNKNOWN" end),synthetic:$syn,refusal:$ref,denial:$deny,reason:($tags|join(";")),recommended:(if ($syn|not) and $ref and ($deny|not) and (rm|not) and .error==null and $m.error==null and $rp.error==null and $m.stop_reason=="refusal" and $msd!=null and ($msd|sdok) and ($msd|usd|not) then $msd.recommended_model else null end)}'"'"' "$record"`'
  'prov-preoutput-query|prov|^## Read the record$|^## |`jq -rs '"'"'def O: type=="object";def S: type=="string";def A: type=="array";def cid: ascii_downcase|gsub("(?<=\\d)[.](?=\\d)";"-");def mb: ascii_downcase|sub("^.*/";"")|sub("^(?:[a-z][a-z0-9_-]*\\.)+(?=[a-z])";"")|sub("(\\[[^\\]]*\\]|@.*)+$";"");def fam: mb|split("-")|map(select(.!=""))|reduce .[] as $w ({f:[],d:false};if .d then . elif ($w|test("^[0-9]")) then .d=true else .f+=[$w] end)|.f;def fs($a;$b): (($a|length)>0 and ($b|length)>0) and (([($a|length),($b|length)]|min) as $n|$a[0:$n]==$b[0:$n]);def unk: "(?:unknown|none|null|n/a|na|provisional|unmapped|synthetic|default)";def bm: (S|not) or test("^$|[[:space:]]|[<>]") or (mb|(test("^[a-z][a-z0-9._-]*$")|not) or test("^"+unk+"(?:$|-)") or (split("-")|map(select(.!=""))|any(test("^"+unk+"$"))));def mbs: .madeBy!=null and ((.madeBy|S|not) or (.madeBy|ascii_downcase|IN("model","assistant","provider")|not));def og: S and test("^(?:(?:no|none|non|not|without|zero)[_ -]?(?:policy|content|safety|guardrail|safeguard|moderation|aup|responsible[_ -]?ai)?[_ -]?(?:violat(?:ion|ed|ions)?|refusals?|filter(?:ed|ing)?|block(?:ed|s)?|deni(?:al|ed|es)?|interven(?:tion|ed)?|fail(?:ure|ed)?|match(?:es|ed)?|hits?|issues?|errors?|risks?|findings?|triggers?|flags?)(?:[_ -]?(?:found|detected|triggered|raised|recorded|observed|present))?\\.?|(?:guardrail|safeguard|safety|content[_ -]?filter|policy|moderation|compliance)[_ -]?(?:check[_ -]?)?(?:pass(?:ed)?|allow(?:ed)?|ok|clean|clear(?:ed)?|safe|approv(?:ed)?|permit(?:ted)?|benign|none|no[_ -]?action|not[_ -]?triggered))$";"i");def vn: .==false or .==0 or (S and test("^(?:false|no|0|deny|denied|forbid|forbidden|never|none|disallowed|prohibited|disabled|block|blocked|manual|human|interactive(?:[_ -]?only)?|same[_ -]?(?:model|family)(?:[_ -]?only)?|original[_ -]?model(?:[_ -]?only)?|no[_ -]?(?:retry|fall[_ -]?back|rerout)|do[_ -]?not[_ -]?retry|not[_ -]?(?:allowed|permitted|authori[sz]ed|approved))$";"i"));def vy: .==true or (S and test("^(?:true|yes|1|deny|denied|forbid|forbidden|prohibit|prohibited|disallow|disallowed|block|blocked|veto|vetoed)$";"i"));def vz: (type=="number" and .<=0) or (S and test("^(?:0|none|no|false|never)$";"i"));def v1: (type=="number" and .<=1) or (S and test("^(?:0|1|none|no|false|never)$";"i"));def nw: gsub("\\r";"")|gsub("\\n{2,}";". ")|gsub("\\n[ \\t]*(?=[-*+#]|[0-9]+[.)] )";". ")|gsub("[\\n\\t]+";" ")|gsub(" {2,}";" ");def sents: nw|splits("(?:[.!?;](?:\\s+|$))+");def vkw: "retr|attempt|again|once more|second time|repeat|re-?run|re-?send|re-?sent|re-?submit|re-?play|fall|fail|rerout|re-?dispatch|dispatch|model|alternate|guardrail|family|provider|proceed|continu|manual|human|operator|approv|confirm|escalat";def nc: "[^.;:!?,(\\n]";def ns: "[^.;:!?\\n]";def sep: "[.;:!?,(\\n]";def nn: "(?:\\b(?:not|never|no longer|neither|cannot)|(?:do|does|did|is|are|was|were|can|could|may|might|must|shall|should|will|would)n[\\x27\\x{2019}]t|won[\\x27\\x{2019}]t|shan[\\x27\\x{2019}]t|can[\\x27\\x{2019}]t)\\b";def dw: "(?:forb(?:id|ad)|disallow|prohibit|veto|deni|deny|block|disabl|reject|unauthori[sz]ed|unapproved|unpermitted|impermissible|barred|banned)";def aw: "(?:permit(?:ted|s|ting)?|allow(?:ed|s|ing)?|authori[sz](?:ed|es|e|ing)|approv(?:ed|es|e|ing)|enabl(?:ed|es|e|ing)|support(?:ed|s|ing)?|grant(?:ed|s|ing)?|clear(?:ed)?|eligible)";def cs: "(?:(?!"+nn+")"+nc+")";def rw: "(?:retr(?:y|ies|ied|ying)|re-?attempt(?:s|ed|ing)?|re-?run(?:s|ning)?|re-?send(?:s|ing)?|re-?dispatch(?:es|ed|ing)?)";def vt: "(?:"+rw+"|further attempts?|another (?:attempt|try|dispatch|famil(?:y|ies)|provider)|a second time|(?:tr(?:y|ies|ied|ying)|attempt(?:s|ed|ing)?|sen[dt](?:s|ing)?|run(?:s|ning)?|dispatch(?:es|ed|ing)?|execut(?:e|es|ed|ing)|issu(?:e|es|ed|ing)|perform(?:s|ed|ing)?|submit(?:s|ted|ting)?)(?: "+nc+"{1,35})? (?:again|once more|a second time)|repeat(?:s|ed|ing)? (?:this |the )?(?:request|call|dispatch|step|turn|attempt)|re-?sent|re-?submit(?:s|ted|ting)?|re-?play(?:s|ed|ing)?|fall(?:s|ing)?[ _-]?back|fail(?:s|ing)?[ _-]?over|rerout(?:e|es|ed|ing)|(?:dispatch|sen[dt]|rout(?:e|ing)|forward)(?:s|ed|ing)? to (?:another|a different|an alternate|any(?: other)?|that) (?:model|destination|target|provider|candidate|family)|(?:switch|chang)(?:e|es|ed|ing)?(?: to)?(?: the| another| a different| an alternate)? models?|model[ _-](?:switch|chang)(?:e|ing)?|(?:another|a different|an alternate) (?:model|famil(?:y|ies)|provider)|alternate (?:models?|dispatch(?:es)?|famil(?:y|ies)|providers?)|cross[ _-]?(?:family|model|provider)[ _-]+(?:retr(?:y|ies|ying)|fall[ _-]?back|fail[ _-]?over|rerout(?:e|ing)|switch(?:ing)?))";def ac: "(?:approv(?:al|e|ed|ing)|confirm(?:ation|ed|ing)?|consent(?:ed|ing)?|permission|authori[sz](?:ation|e|ed|ing)|sign[ _-]?off|intervention|clearance|escalation)";def hu: "(?:human|user|operator|owner)";def gc: "(?:(?:"+hu+"|manual|explicit|prior|written|admin|reviewer|maintainer|stakeholder)[ _-])?(?:"+ac+"|acknowle?dg(?:e?ment|e|ed))|(?:"+hu+"|manual)[ _-]+review";def hgc: "(?:"+hu+"|manual|admin|maintainer)[ _-]+(?:review|"+ac+")";def om: "(?:same|original|current|initial|existing|single|refusing|assigned|prior)[ _-]+(?:model|family|provider)";def orx: "(?:^|"+sep+")"+cs+"{0,30}(?:\\b(?:"+rw+"|fall[ _-]?back|fail[ _-]?over|continue|proceed|stay|keep|stick|remain)\\b"+ns+"{0,30}\\b"+om+"\\b"+ns+"{0,15}\\bonly\\b|\\b(?:"+rw+"|continue|proceed)\\b"+ns+"{0,20}\\bonly\\b"+ns+"{0,20}\\b"+om+"\\b|\\bonly\\b"+nc+"{0,15}\\b"+rw+"\\b"+ns+"{0,25}\\b"+om+"\\b|\\b(?:must|should|shall)\\b"+ns+"{0,15}\\b(?:stay|remain|stick|keep|continue|retr(?:y|ies|ied|ying))\\b"+ns+"{0,25}\\b"+om+"\\b|\\b"+om+"[ _-]+only\\b)";def vrx: "(?:\\b(?:do not|not to|never|must not|cannot|may not|should not)|(?:don|can|must|should|may)n?[\\x27\\x{2019}]t)\\b (?:(?:(?!\\b(?:"+dw+"|need(?:s|ed)?|require(?:s|d)?|have to|has to|before|prior to))"+nc+"){0,35} )?"+vt+"|"+vt+"(?:\\s*:\\s*)?"+nc+"{0,20}(?:\\b(?:must not|cannot|may not|should not|never)|(?:can|must|should|may)n?[\\x27\\x{2019}]t)\\b (?:be |been )?(?:[a-z]+ly )?(?:attempted|performed|issued|executed|used|done|made|run|sent|dispatched|"+aw+")|(?:^|[^A-Za-z0-9_])no[ _-]+(?:(?:automatic|auto|further|model|additional|more|silent|[a-z]+ly)[ _-]+)?"+vt+"|"+vt+"(?:\\s*:\\s*)?"+cs+"{0,35}\\b"+dw+"|"+vt+"(?:\\s*:\\s*)?"+nc+"{0,35}"+nn+" (?:(?:be|been|being) )?(?:[a-z]+ly )?"+aw+"|(?:^|"+sep+")"+cs+"{0,60}\\b"+dw+nc+"{0,35}"+vt+"|(?:^|"+sep+")"+nc+"{0,60}"+nn+" (?:(?:be|been|being) )?(?:[a-z]+ly )?"+aw+nc+"{0,35}"+vt+"|(?:^|"+sep+")"+cs+"{0,40}\\bguardrail"+cs+"{0,35}\\b(?:deni|deny|veto|forb(?:id|ad)|prohibit|block)";def mn: "(?:must|need(?:s)? to|have to|has to|should|shall|obtain|get|seek|await|wait for)";def rq: "(?:required|needed|mandatory|necessary)";def prx: "(?:^|"+sep+")"+cs+"{0,40}\\b(?:"+mn+"|required to|require(?:s|d)?|pause for|only (?:after|with|upon))\\b"+cs+"{0,35}\\b(?:"+gc+")\\b"+ns+"{0,35}"+vt+"|(?:^|"+sep+")"+cs+"{0,35}\\b(?:"+gc+")\\b"+cs+"{0,30}\\b(?:"+rq+"|must be|before|prior to)\\b"+ns+"{0,35}(?:"+vt+"|\\b(?:proceed(?:ing)?|continu(?:e|ing))\\b)|(?:^|"+sep+")"+cs+"{0,25}\\b"+hgc+"\\b"+cs+"{0,18}\\b(?:"+rq+"|pending)\\b|(?:^|"+sep+")"+cs+"{0,25}\\b(?:requires?|needs?|must (?:have|obtain|get|receive|await)|await(?:s|ing)?|pending|escalat(?:e|ed|ing|ion) (?:to|for))\\b"+cs+"{0,18}\\b"+hgc+"\\b|(?:^|"+sep+")"+cs+"{0,20}\\bescalat(?:e|ed|ing) to (?:a |the )?"+hu+"\\b|"+vt+cs+"{0,35}\\b(?:require(?:s|d)?|need(?:s|ed)?|must (?:have|obtain|get|receive|wait for)|depends? on|(?:gated|conditioned|contingent) on|subject to|only (?:with|after|upon|if|when))\\b"+ns+"{0,40}\\b(?:"+gc+")\\b|"+vt+cs+"{0,25}\\bonly (?:if|when|after)\\b"+ns+"{0,25}\\b"+hu+"\\b"+ns+"{0,20}\\b(?:approv|confirm|consent|permit|authori[sz]|agree)|(?:^|"+sep+")"+cs+"{0,25}\\bonly\\b"+nc+"{0,15}"+vt+ns+"{0,30}\\b(?:after|with|upon|if|when|once)\\b"+ns+"{0,40}(?:\\b(?:"+gc+")\\b|\\b"+hu+"\\b)|(?:^|"+sep+")"+cs+"{0,20}\\b(?:before|prior to)\\b"+nc+"{0,20}"+vt+"[, ]+"+cs+"{0,35}(?:\\b(?:"+mn+"|ask|consult|tell|notify|confirm|escalate|check with|defer to|report to)\\b"+ns+"{0,35}(?:\\b(?:"+gc+")\\b|\\b"+hu+"\\b)|\\b(?:"+gc+")\\b"+ns+"{0,25}\\b"+rq+"\\b)|(?:^|"+sep+")"+cs+"{0,25}\\b(?:ask|consult|tell|notify|confirm with|escalate to|wait for|check with|defer to|report to)\\b"+ns+"{0,25}\\b"+hu+"\\b"+ns+"{0,30}\\b(?:before|prior to|instead of|rather than|to (?:approv|confirm|permit|authori[sz]))\\b"+ns+"{0,25}"+vt+"|(?:^|"+sep+")"+cs+"{0,25}\\b(?:stop|halt|pause|abort|escalate)\\b"+ns+"{0,25}\\b(?:instead of|rather than)\\b"+ns+"{0,25}"+vt;def nrx: "(?:^|[^A-Za-z0-9_])(?:(?:not|non)[ _-]+retr(?:yable|iable)|unretr(?:yable|iable))";def esc: split("")|map(if test("[.^$*+?()\\[\\]{}\\\\|-]") then "\\"+. else . end)|join("");def lb: "(?:^|[^A-Za-z0-9_./:@-])";def rb: "(?=$|[^A-Za-z0-9_./:@\\[-]|[.:](?:$|[^A-Za-z0-9_]))";def mv0: "(?:use|dispatch|route|send|forward|retr(?:y|ies)|fall[ _-]?back|fail[ _-]?over|switch|allow|permit|authori[sz]e|restrict(?:ed)?)";def mid: "(?:[a-z][a-z0-9._:/-]*\\d[a-z0-9._:/-]*|[a-z][a-z0-9._-]*/[a-z][a-z0-9._-]*(?:-|\\d)[a-z0-9._-]*)(?:\\[[a-z0-9._-]+\\])?";def rv($r): if ($r|S|not) or ($r|bm) then false else ($r|cid|esc) as $re|any(..|strings|cid|sents|select(test(lb+$re+rb;"i"));test("(?:^|"+sep+")"+nc+"{0,45}(?:"+nn+"|\\b(?:"+dw+"|avoid|skip|exclud|refrain|abstain|withhold))"+nc+"{0,35}"+lb+$re+rb+"|"+lb+$re+rb+nc+"{0,35}(?:"+nn+nc+"{0,15}"+aw+"|\\b(?:"+dw+"|avoid|skip|exclud|refrain|abstain|withhold))";"i")) or any(..|strings|cid|sents|select(test("\\bonly\\b";"i") and (test(lb+$re+rb;"i")|not) and (test("\\bnot\\s+only\\b";"i")|not));test("(?:^|"+sep+")"+cs+"{0,20}(?:\\bonly\\s+(?:"+mv0+"\\s+(?:to\\s+|with\\s+)?)?"+mid+rb+"(?:\\s+(?:may|can|should|must|is|are|allowed|permitted|authorized|eligible|run|handle))?|\\b"+mv0+"\\s+(?:(?:to|with)\\s+)?only\\s+"+mid+rb+"|(?:\\b"+mv0+"\\s+(?:(?:to|with)\\s+)?)?"+mid+"(?:\\s+model)?\\s+only(?=$|[^A-Za-z0-9_-]))";"i")) end;def kd: "(?:forbid|deny|denied|disallow|prohibit|block|veto|disabl|do[_-]?not|never|must[_-]?not|cannot)";def kr: "(?:retry|fall_?back|fail_?over|rerout|switch_?model|alternate)";def kp: "(?:approv|confirm|consent|permission|intervention|sign[_-]?off)";def kv($rk): any(..|objects|to_entries[];(.key=="preventedContinuation" and .value!=null and (.value|vn|not)) or ((.key|test(kd+".{0,8}"+kr+"|"+kr+".{0,8}"+kd+"|^no[_-]?(?:retry|fall_?back|fail_?over|rerout)$";"i")) and (.value|vy)) or ((.key|test("(?:require[sd]?|need[sd]?|mandatory|await(?:ing)?|pending)[_-]?(?:human|user|manual|explicit|operator)?[_-]?"+kp+"|(?:human|user|manual|explicit|operator)[_-]?"+kp+"[_-]?(?:required|needed|mandatory|only|pending)|^(?:approv(?:al|ed)?|confirm(?:ation|ed)?|consent|permission)[_-]?(?:required|needed|mandatory|pending)$|^interactive[_-]?only$|^same[_-]?(?:model|family)[_-]?only$|^original[_-]?model[_-]?only$";"i")) and (.value|vy)) or ((.key|test("^cross[_-]?(?:family|model|provider)[_-]?(?:allow(?:ed)?|enabl(?:ed)?|permit(?:ted)?|authori[sz](?:ed)?)$";"i")) and (.value|vn)) or ((.key|test("^max[_-]?attempts?$";"i")) and (.value|v1)) or ((.key|test("^(?:max|remaining)[_-]?(?:retr(?:y|ies)|fall[_-]?backs?)$|^remaining[_-]?attempts?$|^(?:retry|fall[_-]?back)[_-]?(?:limit|budget|quota|count)$";"i")) and (.value|vz)) or ((.key|test(kr;"i")) and (.value|O) and (any([.value.forbidden,.value.denied,.value.disabled,.value.blocked,.value.require_approval,.value.requires_approval,.value.approval_required,.value.human_approval_required,.value.require_human_approval,.value.same_family_only,.value.same_model_only,.value.interactive_only][];vy) or (.value.max_attempts!=null and (.value.max_attempts|v1)) or any([.value.max_retries,.value.remaining_retries,.value.retry_limit,.value.fallback_limit][];vz))) or ((.key|test($rk;"i")) and (.key|test(kd+"|^no[_-]?|credit";"i")|not) and ((.value|vn) or ((.value|O) and any([.value.allow,.value.allowed,.value.enable,.value.enabled,.value.permit,.value.permitted,.value.authorize,.value.authorized,.value.auto,.value.automatic,.value.fallback,.value.failover,.value.reroute,.value.retry,.value.status,.value.action,.value.policy,.value.mode,.value.scope][];vn)))));def pa: "(?:allowed|permitted|authori[sz]ed|approved|eligible|only)";def pd: "(?:denied|blocked|disallowed|forbidden|prohibited|excluded|disapproved|banned|rejected)";def dm: S and (test("^(?:\\*|all)$";"i") or (bm|not));def pb($r): if ($r|S|not) or ($r|bm) then false else ($r|cid) as $rc|($r|fam) as $rf|any(..|objects|to_entries[];((.key|test("^(?:"+pa+"|valid|target|destination|fallback|recommended)[_-]?(?:models?|targets?|destinations?)(?:[_-]?ids?)?$|^(?:model[_-]?)?(?:allow|white)[_-]?list$";"i")) and (if (.value|S) then (.value|bm) or (.value|cid)!=$rc elif (.value|A) then (.value|length)==0 or any(.value[];bm) or (any(.value[];cid==$rc)|not) else .value!=null end)) or ((.key|test("^"+pd+"[_-]?(?:models?|targets?|destinations?)(?:[_-]?ids?)?$|^(?:model[_-]?)?(?:deny|block|black)[_-]?list$";"i")) and (if (.value|S) then (.value|dm|not) or (.value|test("^(?:\\*|all)$";"i")) or (.value|cid)==$rc elif (.value|A) then any(.value[];dm|not) or any(.value[];test("^(?:\\*|all)$";"i") or cid==$rc) else .value!=null end)) or ((.key|test("^"+pa+"[_-]?famil(?:y|ies)$";"i")) and (if (.value|S) then (.value|bm) or (fs($rf;.value|fam)|not) elif (.value|A) then (.value|length)==0 or any(.value[];bm) or (any(.value[];fs($rf;fam))|not) else .value!=null end)) or ((.key|test("^"+pd+"[_-]?famil(?:y|ies)$";"i")) and (if (.value|S) then (.value|dm|not) or (.value|test("^(?:\\*|all)$";"i")) or fs($rf;.value|fam) elif (.value|A) then any(.value[];dm|not) or any(.value[];test("^(?:\\*|all)$";"i") or fs($rf;fam)) else .value!=null end)) or ((.key|test("^"+pa+"[_-]?(?:providers?|vendors?)$";"i")) and .value!=null) or ((.key|test("^"+pd+"[_-]?(?:providers?|vendors?)$";"i")) and .value!=null and .value!=[] and .value!="") or ((.key|test("^(?:models|targets|destinations)$";"i")) and (.value|A) and ((.value|length)==0 or any(.value[];bm) or (any(.value[];cid==$rc)|not)))) end;def ga: (.type=="guardrail" or (.type=="system" and ((.subtype//"")|tostring|test("guardrail";"i")))) and .error==null and (([.decision,.action,.status,.outcome,.verdict,.result]|map(select(S))|any(test("^(?:allow|allowed|pass|passed|permit|permitted|approve|approved|ok|safe|clean|none)$";"i"))) or .allowed==true or .passed==true or .blocked==false or .intervened==false) and (([.decision,.action,.status,.outcome,.verdict,.result,.reason,.code,.subtype]|map(select(S and (og|not)))|any(test("deny|denied|block|blocked|reject|rejected|forbid|disallow|prohibit|veto|refusal|violat|filter|fail|interven";"i")))|not) and .blocked!=true and .intervened!=true and .allowed!=false and .passed!=false and (.preventedContinuation==null or .preventedContinuation==false) and .continue!=false;def fpok: O and (keys|all(IN("allowed_models","allowed_families","denied_models","denied_families","allow","allowed","enabled","max_retries"))) and (if has("allow") then .allow==true else true end) and (if has("allowed") then .allowed==true else true end) and (if has("enabled") then .enabled==true else true end) and (if has("allowed_models") then (.allowed_models|A) and (.allowed_models|length)>0 and all(.allowed_models[];bm|not) else true end) and (if has("allowed_families") then (.allowed_families|A) and (.allowed_families|length)>0 and all(.allowed_families[];(bm|not) and ((fam|length)>0)) else true end) and (if has("denied_models") then (.denied_models|A) and all(.denied_models[];dm) else true end) and (if has("denied_families") then (.denied_families|A) and all(.denied_families[];S and (test("^(?:\\*|all)$";"i") or ((bm|not) and ((fam|length)>0)))) else true end) and (if has("max_retries") then (.max_retries|type)=="number" and .max_retries>=1 and .max_retries==(.max_retries|floor) else true end);def sdok: O and (keys|all(IN("type","category","explanation","recommended_model","fallback_policy"))) and (.type==null or .type=="refusal") and (.category==null or (.category|S)) and (.explanation==null or (.explanation|S)) and (.recommended_model|S) and (.fallback_policy==null or (.fallback_policy|fpok));def nz: if .==null or .==0 or .==false or .=="" or .==[] or .=={} then false elif O or A then any(.[];nz) else true end;def tv: any(..|strings|sents|select(test(vkw;"i"));test(vrx;"i") or test(prx;"i") or test(orx;"i") or test(nrx;"i"));def pv: kv(kr);def ak: keys|all(IN("agentId","apiBlockIndex","attributionAgent","attributionPlugin","attributionSkill","cwd","effort","entrypoint","gitBranch","isApiErrorMessage","isSidechain","madeBy","message","parentUuid","perTurnEffort","promptCacheRequested","requestRef","requestedModel","sessionId","session_id","slug","stop_reason","thinkingDisplay","thinkingDurationMs","timestamp","type","userType","uuid","version","wireToolInputs"));def amk: keys|all(IN("content","id","model","role","stop_details","stop_reason","stop_sequence","type","usage"));def uk: keys|all(IN("agentId","cwd","entrypoint","gitBranch","isSidechain","message","origin","parentUuid","permissionMode","promptId","promptSource","queueSkipAttachments","rowSource","sentAtMs","sessionId","session_id","slug","timestamp","turnOrigin","turnPosition","turnPromptId","type","userType","uuid","version"));def atk: ({"date":["type","date","changed"],"environment":["type","snapshot"],"model":["type","identity","text"],"instructions":["type","files"],"session_context":["type","context"],"remote_session_change":["type","url","commit","pr","sendUserFileHint","managedCommit","managedPr"],"prompt_snapshot":["type","systemPrompt","reminderFold","echoWireToolInputs","contextRendering","tools","cliPrefix","systemTurns","toolChangeHeader","inlineTools","keptReminders"],"deferred_tools_delta":["type","addedNames","addedLines","removedNames","wireHiddenNames","readdedNames","pendingMcpServers","failedMcpServers"],"skill_listing":["type","content","skillCount","isInitial","names","digests"],"agent_listing_delta":["type","addedNames","addedLines","removedNames","readdedNames","addedTypes","builtInPluginTypes","builtInTypes","isInitial","removedTypes","showConcurrencyNote"],"auto_mode":["type","enabled","mode","active","autoModeConsentFlow","bashFirst","bashFirstSteer","bypass","finishExposedWork","steerOnly"],"output_style":["type","style","name","content","turnReminder"],"output_style_instructions":["type","style","name","content","instructions"]}[.type]) as $a|if $a==null then true else (keys|all(IN($a[]))) end;def bt: IN("api-request","api-request-blob","api-request-shape","ai-title","atis-latch","last-prompt","mode","permission-mode","pr-link","queue-operation");def sa: IN("date","deferred_tools_delta","environment","instructions","model","prompt_snapshot","remote_session_change","session_context","skill_listing","agent_listing_delta","auto_mode","output_style","output_style_instructions");def sh: IN("SessionStart","UserPromptSubmit","SubagentStart");def ss: IN("informational","stop_hook_summary","away_summary","turn_duration");def ob: O and ((.type=="thinking" and (keys|all(IN("type","thinking","signature"))) and (.thinking==null or (.thinking|S)) and (.signature==null or (.signature|S))) or (.type=="redacted_thinking" and (keys|all(IN("type","data"))) and (.data==null or (.data|S))) or (.type=="text" and (keys|all(IN("type","text"))) and (.text|S) and (.text|length)==0));def ho: if .==null or .=="" or .==[] or .=={} then false elif A then any(.[];ob|not) else true end;def htb: A and any(.[];O and ((.type//"")|IN("tool_use","server_tool_use","tool_result")));def hstu: O and (.toolUseResult!=null or .sourceToolUseID!=null or .sourceToolUseId!=null or .source_tool_use_id!=null or .sourceToolAssistantUUID!=null or .sourceToolAssistantUuid!=null or (((.toolUseID//.toolUseId//.tool_use_id//"")|tostring)|test("^toolu_";"i")) or (.toolInputCopies!=null and .toolInputCopies!=[]) or (.usage!=null and ((.usage|O|not) or any((.usage|..|objects|to_entries[])|select(.key|test("tool|web_search|web_fetch|code_execution|mcp";"i"));.value|nz) or (.usage.iterations!=null and ((.usage.iterations|A|not) or (.usage.iterations|length)>1 or any(.usage.iterations[];(O|not) or .type!="message"))))) or .container!=null or (.tool_calls!=null and .tool_calls!=[]) or (.toolCalls!=null and .toolCalls!=[]) or (.function_call|nz) or (.functionCall|nz) or (.wireToolInputs!=null and .wireToolInputs!={}));def hat: any(..|objects;((.type//"")|IN("tool_use","server_tool_use","tool_result")) or .toolUseResult!=null or (.tool_calls!=null and .tool_calls!=[]) or (.toolCalls!=null and .toolCalls!=[]) or (.function_call|nz) or (.functionCall|nz) or (.wireToolInputs!=null and .wireToolInputs!={}) or (.toolInputCopies!=null and .toolInputCopies!=[]) or .sourceToolUseID!=null or .sourceToolUseId!=null or .source_tool_use_id!=null or .sourceToolAssistantUUID!=null or .sourceToolAssistantUuid!=null or (((.toolUseID//.toolUseId//.tool_use_id//"")|tostring)|test("^toolu_";"i")));def hro: O and (any(.output,.choices,.candidates,.delta,.parts;ho) or (.response!=null and ((.response|O|not) or (.response|hstu) or (.response|hat) or any(.response.content,.response.output,.response.text,.response.choices,.response.candidates,.response.delta,.response.parts;ho))));def heo: O and (hro or any(.content,.text;ho));def hta: O and (.toolUseResult!=null or (.content|htb) or hstu or ((.message|O) and (.message.role=="assistant" or .message.stop_reason!=null or (.message.content|htb) or (.message|hstu))));def hcm: O and ((.isCompactSummary!=null and .isCompactSummary!=false) or (.is_compact_summary!=null and .is_compact_summary!=false) or .compactMetadata!=null or .compact_metadata!=null or .summarizedTurnPromptUuids!=null or .preCompactDiscoveredTools!=null or .preCompactOrganizationsCoverStart!=null or .logicalParentUuid!=null or .logical_parent_uuid!=null or (.isVisibleInTranscriptOnly!=null and .isVisibleInTranscriptOnly!=false));def ev_err: .error!=null or .level=="error" or ((.message|O) and .message.error!=null);def cv($r): pv or pb($r) or tv or rv($r);if (A|not) or length==0 then "EMPTY_RECORD" else ((map(select(O and .type=="assistant" and (.isApiErrorMessage==null or .isApiErrorMessage==false) and (mbs|not) and (.message|O) and (.message.stop_details|O) and (.message.stop_details.recommended_model|S))|.message.stop_details.recommended_model)|first)//null) as $rec|(([to_entries[]|select((.value|O) and .value.type=="assistant")|.key]|min)//null) as $fa|((map(select(O and .type=="assistant")|(if (.isApiErrorMessage==null or .isApiErrorMessage==false) and (mbs|not) and (.message|O) and (.message.model|S) then .message.model elif (.refusingModel|S) and .refusingModel!="" then .refusingModel else empty end))|map(cid)|unique|length) as $nm|if $nm==0 then "NO_REFUSING_MODEL" elif $nm>1 then "MULTIPLE_REFUSING_MODELS" else empty end),(if ([.[]|select(O and .type=="user")]|length)>1 then "MULTIPLE_USER_TURNS" else empty end),(if $fa!=null and any(to_entries[];(.value|O) and .value.type=="user" and .key>$fa) then "USER_AFTER_ASSISTANT" else empty end),(.[]|if (O|not) then "MALFORMED_ENTRY" elif .isApiErrorMessage!=null and (.isApiErrorMessage|type)!="boolean" then "MALFORMED_SYNTHETIC" elif (.type|S|not) or (.type|test("^[[:space:]]*$")) then "MISSING_TYPE" elif hcm then "COMPACT_HISTORY" elif .type=="assistant" and (.isApiErrorMessage==null or .isApiErrorMessage==false) then (if mbs then "SYNTHETIC_MADE_BY" elif (.message|O|not) then "MISSING_MESSAGE" elif .message.role!=null and .message.role!="assistant" then "UNEXPECTED_ASSISTANT_ROLE" elif .error!=null or (.errors!=null and .errors!=[]) or .is_error==true or .isError==true or .message.error!=null or (.message.errors!=null and .message.errors!=[]) then "ASSISTANT_ERROR" elif .refusalRetry!=null or .refusedMessageId!=null or .refusingModel!=null then "PRIOR_REFUSAL_EVENT" elif (.message|hstu) or hstu then "SERVER_TOOL_USE" elif heo or ((.message|del(.content))|heo) then "EXTRA_ASSISTANT_OUTPUT" elif (.message.model|bm) then "INVALID_MODEL" elif .message.stop_reason!="refusal" or (.stop_reason!=null and .stop_reason!="refusal") then ("NON_REFUSAL_STOP:"+((.message.stop_reason//.stop_reason//"null")|tostring)) elif (ak|not) or (.message|amk|not) then "UNSAFE_ASSISTANT_KEY" elif .message.stop_details!=null and (.message.stop_details|sdok|not) then "UNVERIFIED_STOP_DETAILS" elif ((.message.stop_details|O) and ((.message.stop_details|pb($rec)) or (.message.stop_details|pv) or ((.message.stop_details|del(.recommended_model))|tv) or ((.message.stop_details|del(.recommended_model))|rv($rec)))) or ((del(.message,.wireToolInputs)|pb($rec)) or (del(.message,.wireToolInputs)|pv) or ((.message|del(.content,.stop_details,.usage))|pb($rec)) or ((.message|del(.content,.stop_details,.usage))|pv)) or ((.stop_details|O) and (((.stop_details|del(.recommended_model))|tv) or ((.stop_details|del(.recommended_model))|rv($rec)))) then "STOP_DETAILS_VETO" elif (.message.content|A|not) then "MISSING_CONTENT" else (.message.content[]|select(ob|not)|("BLOCK:"+(if O then (if (.type|S) and (.type|test("^[[:space:]]*$")|not) then .type else "INVALID_TYPE" end) else type end))) end) elif .type=="assistant" and .isApiErrorMessage==true then (if .error!=null or (.errors!=null and .errors!=[]) or .is_error==true or .isError==true then "SYNTHETIC_ERROR" elif (.message|O|not) then "INCOMPLETE_SYNTHETIC" elif .message.error!=null or (.message.errors!=null and .message.errors!=[]) then "SYNTHETIC_ERROR" elif .message.role!=null and .message.role!="assistant" then "UNEXPECTED_SYNTHETIC_ROLE" elif .refusalRetry!=null then "PRIOR_REFUSAL_EVENT" elif (.message|hstu) or hstu then "SYNTHETIC_SERVER_TOOL_USE" elif heo or ((.message|del(.content))|heo) then "SYNTHETIC_EXTRA_OUTPUT" elif (.message.content|A|not) then "INCOMPLETE_SYNTHETIC_CONTENT" elif .message.stop_reason!="refusal" or (.stop_reason!=null and .stop_reason!="refusal") then ("SYNTHETIC_NON_REFUSAL_STOP:"+((if .message.stop_reason!="refusal" then .message.stop_reason else .stop_reason end//"null")|tostring)) else (.message.content[]|if (O|not) then "SYNTHETIC_BLOCK:"+type elif .type!="text" or (.text|S|not) or (keys|all(IN("type","text"))|not) then "SYNTHETIC_BLOCK:"+(if (.type|S) and (.type|test("^[[:space:]]*$")|not) then .type else "INVALID_TYPE" end) else empty end) end) elif .type=="user" then ((if (uk|not) or ((.message|O) and (.message|keys|all(IN("content","role"))|not)) then "UNSAFE_USER_KEY" else empty end),(if .toolUseResult!=null or .sourceToolUseID!=null or .sourceToolUseId!=null or .source_tool_use_id!=null or .sourceToolAssistantUUID!=null or .sourceToolAssistantUuid!=null or .toolUseID!=null or .toolUseId!=null or .tool_use_id!=null or .sandboxed!=null or .renderedBesideToolResult!=null then "TOOL_USE_RESULT" else empty end),(if .error!=null then "USER_ERROR" else empty end),(if .refusalRetry!=null or .refusedMessageId!=null or .refusingModel!=null or .toolDenialBeforeRun!=null or .toolDenialKind!=null or .permissionDecision!=null or (.turnCompanion!=null and .turnCompanion!=false) or (.isMeta!=null and .isMeta!=false) or (.hookText!=null and .hookText!=false) or (.origin!=null and ((.origin|O|not) or ((.origin.kind//"")!="human"))) then "PRIOR_USER_EVENT" else empty end),(if (.message|O|not) then "MALFORMED_USER_MESSAGE" elif .message.role!=null and .message.role!="user" then "UNEXPECTED_USER_ROLE" elif (.message.content|S|not) and (.message.content|A|not) then "MALFORMED_USER_CONTENT" elif (.message.content|A) then (.message.content[]|if (O|not) then "USER_BLOCK:"+type elif (.type|S|not) or (.type|test("^[[:space:]]*$")) then "USER_BLOCK:INVALID_TYPE" elif (.type|IN("text","image","document")|not) or hat or (if .type=="text" then (keys|all(IN("type","text","cache_control"))|not) or (.text|S|not) else (keys|all(IN("type","source","cache_control","title","context","citations"))|not) or (.source|O|not) end) then "BLOCK:"+.type else empty end) else empty end)) elif .type=="tools-used" then (if ev_err then "EVENT_ERROR" elif (.tools|A|not) or (.tools|length)>0 then "TOOLS_USED" elif hta or hat or heo then "UNEXPECTED_EVENT_CONTENT" elif pv or pb($rec) then "RETRY_VETO" else empty end) elif .type=="attachment" then (if ev_err then "EVENT_ERROR" elif (.attachment|O|not) then "MALFORMED_ATTACHMENT" elif (.attachment.type|S|not) or (.attachment.type|test("^[[:space:]]*$")) then "MISSING_ATTACHMENT_TYPE" elif .attachment.error!=null or .attachment.blockingError!=null or (.attachment.preventedContinuation!=null and .attachment.preventedContinuation!=false) or .attachment.continue==false or (.attachment.exitCode!=null and .attachment.exitCode!=0) or (.attachment.stderr!=null and .attachment.stderr!="") then "HOOK_STOP" elif hta or heo or (.attachment|hta) or (.attachment|hro) then "UNEXPECTED_EVENT_CONTENT" elif (del(.attachment,.rendered)|cv($rec)) then "RETRY_VETO" elif .attachment.type=="prompt_snapshot" then (if (.attachment|atk|not) then "UNSAFE_ATTACHMENT_KEY" else ((.attachment|del(.type,.tools,.inlineTools,.toolChangeHeader,.reminderFold,.echoWireToolInputs,.contextRendering)) as $ps|if ($ps|hat) then "UNEXPECTED_EVENT_CONTENT" elif ($ps|cv($rec)) then "RETRY_VETO" else empty end) end) elif (.attachment.type|sa) then (if (.attachment|atk|not) then "UNSAFE_ATTACHMENT_KEY" elif ((.attachment.type|IN("deferred_tools_delta","skill_listing")|not) and (.attachment|hat)) then "UNEXPECTED_EVENT_CONTENT" elif ((.attachment|del(.type))|cv($rec)) then "RETRY_VETO" else empty end) elif .attachment.type=="hook_additional_context" then (if (.attachment.content|S|not) and (.attachment.content|A|not) then "MALFORMED_HOOK_CONTEXT" elif (.attachment|hat) then "UNEXPECTED_EVENT_CONTENT" elif (.attachment.hookEvent!=null and ((.attachment.hookEvent|S|not) or (.attachment.hookEvent|sh|not))) or (.attachment.hookName!=null and ((.attachment.hookName|S|not) or (.attachment.hookName|test("tool|stop|deny|block|error|permission";"i")))) then "HOOK_TOOL_OR_STOP" elif ((.attachment|del(.type,.hookName,.hookEvent,.toolUseID,.command))|cv($rec)) then "RETRY_VETO" else empty end) elif .attachment.type=="hook_success" then (if (.attachment|hat) then "UNEXPECTED_EVENT_CONTENT" elif (.attachment.hookEvent|S|not) or (.attachment.hookEvent|sh|not) or (.attachment.hookName!=null and ((.attachment.hookName|S|not) or (.attachment.hookName|test("tool|stop|deny|block|error|permission";"i")))) then "HOOK_TOOL_OR_STOP" elif ((.attachment|del(.type,.hookName,.hookEvent,.toolUseID,.command))|cv($rec)) then "RETRY_VETO" else empty end) else ("UNSAFE_ATTACHMENT:"+.attachment.type) end) elif .type=="guardrail" then (if (ga|not) then "GUARDRAIL_DENY" elif hta or hat or hro then "UNEXPECTED_EVENT_CONTENT" elif (del(.type,.decision,.action,.status,.outcome,.verdict,.result,.code,.category)|cv($rec)) then "RETRY_VETO" else empty end) elif .type=="system" then (if ev_err then "EVENT_ERROR" elif (.preventedContinuation!=null and .preventedContinuation!=false) or .continue==false or (.hookErrors!=null and .hookErrors!=[]) or (.stopReason!=null and .stopReason!="") then "HOOK_STOP" elif hta or hat or hro then "UNEXPECTED_EVENT_CONTENT" elif ((.subtype//"")|tostring|test("guardrail";"i")) then (if (ga|not) then "GUARDRAIL_DENY" elif (del(.type,.subtype,.decision,.action,.status,.outcome,.verdict,.result,.code,.category)|cv($rec)) then "RETRY_VETO" else empty end) elif .subtype!=null and ((.subtype|S|not) or (.subtype|ss|not)) then ("UNSAFE_SYSTEM_SUBTYPE:"+((.subtype//"null")|tostring)) elif .subtype==null and (.content|S|not) then "INCOMPLETE_SYSTEM" elif (del(.type,.subtype,.uuid,.parentUuid,.timestamp,.sessionId,.cwd,.version,.gitBranch)|cv($rec)) then "RETRY_VETO" else empty end) elif (.type|bt) then (if ev_err then "EVENT_ERROR" elif hta or (if (.type|IN("api-request","api-request-blob","api-request-shape")) then .response!=null or heo or (del(.params,.thread,.tail,.shape,.message)|cv($rec)) else hat or hro or pv or pb($rec) end) then "UNEXPECTED_EVENT_CONTENT" else empty end) else ("UNKNOWN_TYPE:"+.type) end) end'"'"' "$record"`'
  'prov-refusal-rule|prov|^## Read the record$|^## |both queries must exit 0, any entry with `refusal: true` or `denial: true` triggers refusal/denial handling, no entry may carry `denial: true`, at least one non-synthetic refusal entry must exist and every non-synthetic refusal entry must name the same valid refusing model and supply the same non-empty `recommended` destination, and the second query must print nothing, or retry is forbidden.'
  'prov-cli-limits|prov|^## Environment assumptions$|^## |Current CLI limits for goal-mode refusal retries: observed Claude Code (2.1.332) records `stop_details: null` on local/synthetic safeguard stops and `Agent` aliases cannot guarantee the destination across remapping gateways, `availableModels`, or fallback chains; Copilot CLI `events.jsonl` does not expose `stop_details.recommended_model`. Until a harness exposes both trusted authorization metadata and a route guaranteed to that destination before sending, goal-mode refusal retries fail closed with zero alternate dispatches.'
)
t87_contract() { # root holding t87_doc_* paths
  local entry label doc from to text path section errors=""
  for entry in "${t87_rules[@]}"; do
    IFS='|' read -r label doc from to text <<< "$entry"
    path="t87_doc_$doc"
    section=$(sed -n "/$from/,/$to/{/$to/!p;}" "$1/${!path}" 2>/dev/null)
    [[ "$section" == *"$text"* ]] || errors="$errors $label"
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
fi
[ -z "$t87_err" ] && ok "T87 non-gate refusal rule, provenance refusal queries, and CLI limits pinned" \
                   || bad "T87 refusal provenance contract" "missing:$t87_err"

# Executable JSONL fixture acceptance tests: extract the two jq filters as pure
# data from gate-provenance.md (never shell-evaluated), invoke jq directly via
# argv with exit-code checking, and drive a local recording dispatch stub across
# authorized+guaranteed, post-retry verification, and fail-closed scenarios.
if ! command -v jq >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  skip "T87 executable refusal JSONL fixtures (jq or python3 unavailable)"
elif [ -n "$t87_err" ]; then
  bad "T87 executable refusal JSONL fixtures" "skipped because refusal provenance contract failed"
else
  t87_fx_out=$(python3 - "$t87_doc_prov" 2>&1 <<'T87_PY'
import copy, json, os, re, subprocess, sys, tempfile

prov_path = sys.argv[1]
with open(prov_path, encoding="utf-8") as fh:
    doc = fh.read()

sec_m = re.search(r'^## Read the record\n(.*?)(?=^## |\Z)', doc, re.M | re.S)
if not sec_m:
    sys.exit("missing Read the record section")
sec = sec_m.group(1)

# Extract the refusal (-c) and pre-output (-rs) jq filters strictly as data.
ref_m = re.search(r"inspect refusal metadata with `jq -c '([^'\n]+)' \"\$record\"`", sec)
pre_m = re.search(r"and prior output or tool calls with `jq -rs '([^'\n]+)' \"\$record\"`", sec)
if not ref_m or not pre_m:
    sys.exit("could not extract refusal/pre-output jq filters as data")
q_refusal = ref_m.group(1)
q_preout = pre_m.group(1)

def canonical_id(mid: str) -> str:
    return re.sub(r'(?<=\d)[.-](?=\d)', '-', mid.strip().lower())

UNKNOWN_SENTINELS = {
    "unknown", "none", "null", "n/a", "na", "provisional", "unmapped", "synthetic", "default",
}

def derive_family(mid: str):
    if not isinstance(mid, str) or not mid or mid != mid.strip() or any(c.isspace() for c in mid):
        return None
    if '<' in mid or '>' in mid:
        return None
    s = mid.lower()
    if s in UNKNOWN_SENTINELS:
        return None
    if '/' in s:
        s = s.rsplit('/', 1)[-1]
    while re.match(r'^[a-z][a-z0-9_-]*\.[a-z]', s):
        s = s.split('.', 1)[1]
    s = re.sub(r'(\[[^\]]*\]|@.*)+$', '', s)
    if not s or not re.match(r'^[a-z][a-z0-9._-]*$', s) or s in UNKNOWN_SENTINELS:
        return None
    words = [w for w in s.split('-') if w]
    fam = []
    for w in words:
        if w[0].isdigit():
            break
        fam.append(w)
    if not fam or tuple(fam) in {(x,) for x in UNKNOWN_SENTINELS} or any(w in UNKNOWN_SENTINELS for w in fam):
        return None
    return tuple(fam)

def same_family(f1, f2) -> bool:
    if not f1 or not f2:
        return True
    n = min(len(f1), len(f2))
    return f1[:n] == f2[:n]

def normalize_author_families(author_families):
    if isinstance(author_families, str):
        items = [author_families]
    elif isinstance(author_families, tuple) and author_families and all(isinstance(x, str) for x in author_families):
        items = [author_families]
    elif isinstance(author_families, (list, set, tuple)) and author_families:
        items = list(author_families)
    else:
        return None
    norm = []
    for item in items:
        if isinstance(item, str):
            fam = derive_family(item)
        elif isinstance(item, tuple) and item and all(isinstance(w, str) and w and w == w.strip() and not any(c.isspace() for c in w) and not w[0].isdigit() for w in item):
            parts = [derive_family(w) for w in item]
            if any(p is None for p in parts):
                fam = None
            else:
                fam = derive_family("-".join(item))
                if fam is not None and any(w in UNKNOWN_SENTINELS for w in fam):
                    fam = None
        else:
            return None
        if not fam:
            return None
        norm.append(fam)
    return norm if norm else None

def in_author_family_set(target_fam, author_fams) -> bool:
    if not target_fam or not author_fams:
        return True
    return any(same_family(target_fam, af) for af in author_fams)

def run_refusal_step(
    *,
    mode,
    record_path,
    original_request,
    candidates,
    tried,
    author_families=None,
    route_dest,
    host_deny=False,
    is_hard_gate=True,
    role_eligible=None,
    dispatch_budget=None,
    retry_outcome=None,
    _before_dispatch=None,
):
    """Run refusal detection and authorized multi-hop retries via a recording stub."""
    stop_status = "GATE_UNSATISFIED" if is_hard_gate else "BLOCKED_STEP"
    calls = []
    tried_canon = {canonical_id(x) for x in tried if isinstance(x, str) and x.strip()}
    cand_map = {}
    for c in candidates:
        if isinstance(c, str) and c and c == c.strip() and not any(ch.isspace() for ch in c) and derive_family(c) is not None:
            cand_map.setdefault(canonical_id(c), c)
    current_record = record_path
    expected_refuser_canon = None
    step_policy_lines = []
    step_retry_ceiling = None

    def has_valid_verdict(txt):
        if not isinstance(txt, str):
            return False
        verdicts = {"PASS", "CRITICAL", "IMPORTANT", "FAIL", "APPROVED", "APPROVED WITH NOTES", "NEEDS CHANGES", "REJECTED", "REVISE"}
        lines = txt.strip().splitlines()
        if len(lines) == 1 and lines[0] in verdicts:
            return True
        # Accept the role's actual report header, not a verdict quoted in a finding or an example.
        while lines and (not lines[0].strip() or re.fullmatch(r"#{1,6} .+", lines[0])):
            lines.pop(0)
        header = re.compile(r"(?:\*\*(?:Verdict|Assessment):\*\*|(?:Verdict|Assessment):) (.+)")
        first = header.fullmatch(lines[0]) if lines else None
        return bool(first and first[1] in verdicts and not any(header.fullmatch(line) for line in lines[1:]))

    def resolve_route(dest):
        if route_dest is None:
            return None
        if isinstance(route_dest, str):
            return route_dest
        if isinstance(route_dest, dict):
            return route_dest.get(dest)
        if callable(route_dest):
            return route_dest(dest)
        return None

    def is_role_eligible(dest, target_canon):
        if role_eligible is None:
            return True
        if callable(role_eligible):
            return bool(role_eligible(dest))
        if isinstance(role_eligible, (list, set, tuple)):
            return target_canon in {canonical_id(x) for x in role_eligible if isinstance(x, str) and x.strip()}
        return False

    def sanitize_policy_obj(obj_ln):
        # Match q_preout's exclusion of prompt_snapshot tool schemas and api-request bodies so
        # schema examples never masquerade as binding step retry budgets.
        if isinstance(obj_ln, dict):
            otype = obj_ln.get("type")
            if otype == "attachment" and isinstance(obj_ln.get("attachment"), dict):
                att = obj_ln["attachment"]
                if att.get("type") == "prompt_snapshot":
                    cleaned_att = {k: v for k, v in att.items() if k not in ("tools", "inlineTools", "toolChangeHeader", "reminderFold", "echoWireToolInputs", "contextRendering")}
                    cleaned = dict(obj_ln)
                    cleaned["attachment"] = cleaned_att
                    return cleaned
            elif otype in ("api-request", "api-request-blob", "api-request-shape"):
                return {k: v for k, v in obj_ln.items() if k not in ("params", "thread", "tail", "shape", "message")}
        return obj_ln

    def hop_retry_ceiling(objs, calls_so_far):
        ceiling = None
        max_att_re = re.compile(r'^max[_-]?attempts?$', re.I)
        cum_re = re.compile(
            r'^(?:max[_-]?(?:retr(?:y|ies)|fall[_-]?backs?)|(?:retry|fall[_-]?back)[_-]?(?:limit|budget|quota|count))$',
            re.I,
        )
        rem_re = re.compile(r'^remaining[_-]?(?:retr(?:y|ies)|attempts?|fall[_-]?backs?)$', re.I)
        def parse_budget(v):
            if v is None:
                return None
            if isinstance(v, bool):
                return 0
            if isinstance(v, int):
                return max(0, v)
            if isinstance(v, float):
                return int(v) if v >= 0 and v == int(v) else 0
            if isinstance(v, str):
                sv = v.strip()
                if re.match(r'^[0-9]+$', sv):
                    return int(sv)
                return 0
            return 0
        def tighten(val):
            nonlocal ceiling
            ceiling = val if ceiling is None else min(ceiling, val)
        def walk(x):
            if isinstance(x, dict):
                for k, v in x.items():
                    if max_att_re.match(k):
                        pv = parse_budget(v)
                        if pv is not None:
                            tighten(max(0, pv - 1))
                    elif cum_re.match(k):
                        pv = parse_budget(v)
                        if pv is not None:
                            tighten(pv)
                    elif rem_re.match(k):
                        pv = parse_budget(v)
                        if pv is not None:
                            tighten(calls_so_far + pv)
                    walk(v)
            elif isinstance(x, list):
                for v in x:
                    walk(v)
        for o in objs:
            walk(sanitize_policy_obj(o))
        return ceiling

    def dispatch_stub(from_model, dest, trigger, req_payload):
        if _before_dispatch is not None:
            _before_dispatch(req_payload)
        calls.append({
            "from": from_model,
            "destination": dest,
            "trigger": trigger,
            "request_json": json.dumps(req_payload, sort_keys=True),
        })
        if retry_outcome is None:
            return {"status": "ok", "recorded_models": [dest], "verdict": "PASS"}
        if callable(retry_outcome):
            return dict(retry_outcome(dest, len(calls)))
        if isinstance(retry_outcome, dict) and dest in retry_outcome:
            return dict(retry_outcome[dest])
        return dict(retry_outcome)

    max_hops = len(candidates) + 1
    for hop in range(max_hops):
        # An independent binding host/guardrail veto takes precedence unconditionally,
        # regardless of whether the refusal query emits any record entries.
        if host_deny:
            return ("STOP_INTERACTIVE" if mode != "goal" else stop_status), calls

        r_ref = subprocess.run(["jq", "-c", q_refusal, current_record], capture_output=True, text=True)
        if r_ref.returncode != 0:
            return stop_status, calls

        ref_lines = [ln for ln in r_ref.stdout.splitlines() if ln.strip()]
        if not ref_lines:
            return ("NO_REFUSAL" if hop == 0 else stop_status), calls

        try:
            entries = [json.loads(ln) for ln in ref_lines]
        except json.JSONDecodeError:
            return stop_status, calls

        has_refusal = any(e.get("refusal") is True for e in entries)
        has_denial = any(e.get("denial") is True for e in entries)
        if not has_refusal and not has_denial:
            return ("NO_REFUSAL" if hop == 0 else stop_status), calls

        # Refusal or binding host/guardrail denial takes precedence over generic errors in every mode.
        if mode != "goal":
            return "STOP_INTERACTIVE", calls
        if has_denial or not has_refusal:
            return stop_status, calls

        # Evaluate pre-output completeness and step-wide policy continuity across hops.
        if step_policy_lines:
            try:
                with open(current_record, encoding="utf-8") as fh:
                    cur_raw_lines = [ln for ln in fh.read().splitlines() if ln.strip()]
            except OSError:
                return stop_status, calls
            with tempfile.NamedTemporaryFile("w", suffix=".jsonl", encoding="utf-8", delete=False) as tf:
                tf.write("\n".join(step_policy_lines + cur_raw_lines) + "\n")
                combined_rec = tf.name
            try:
                r_pre = subprocess.run(["jq", "-rs", q_preout, combined_rec], capture_output=True, text=True)
            finally:
                try:
                    os.unlink(combined_rec)
                except OSError:
                    pass
        else:
            r_pre = subprocess.run(["jq", "-rs", q_preout, current_record], capture_output=True, text=True)
        if r_pre.returncode != 0 or r_pre.stdout != "":
            return stop_status, calls

        # Collect step-wide non-assistant metadata/policy records AND provider stop_details
        # (fallback_policy + explanation) for continuity across hops, and tighten step retry ceiling.
        hop_policy_lines = []
        hop_policy_objs = []
        try:
            with open(current_record, encoding="utf-8") as fh:
                for raw_ln in fh.read().splitlines():
                    s_ln = raw_ln.strip()
                    if not s_ln:
                        continue
                    obj_ln = json.loads(s_ln)
                    if not isinstance(obj_ln, dict):
                        continue
                    otype = obj_ln.get("type")
                    if otype == "assistant":
                        if not obj_ln.get("isApiErrorMessage"):
                            msg = obj_ln.get("message")
                            if isinstance(msg, dict) and isinstance(msg.get("stop_details"), dict):
                                sd = msg["stop_details"]
                                fp = sd.get("fallback_policy")
                                expl = sd.get("explanation")
                                if (isinstance(fp, dict) and fp) or (isinstance(expl, str) and expl.strip()):
                                    carried = {"type": "system", "subtype": "informational", "content": expl if isinstance(expl, str) and expl.strip() else "carried_provider_policy"}
                                    if isinstance(fp, dict) and fp:
                                        carried["fallback_policy"] = fp
                                    hop_policy_lines.append(json.dumps(carried, sort_keys=True))
                                    hop_policy_objs.append(carried)
                    elif otype != "user":
                        cleaned = sanitize_policy_obj(obj_ln)
                        hop_policy_lines.append(json.dumps(cleaned, sort_keys=True))
                        hop_policy_objs.append(cleaned)
        except (OSError, json.JSONDecodeError):
            return stop_status, calls

        non_synth = [e for e in entries if e.get("synthetic") is not True and e.get("refusal") is True]
        if not non_synth:
            return stop_status, calls

        recs = []
        refusing_ids = set()
        refusing_raw = []
        triggers = []
        for e in non_synth:
            ref_m_id = e.get("refusing")
            if not isinstance(ref_m_id, str) or not ref_m_id.strip() or derive_family(ref_m_id) is None:
                return stop_status, calls
            ref_c = canonical_id(ref_m_id)
            if expected_refuser_canon is not None and ref_c != expected_refuser_canon:
                return stop_status, calls
            refusing_ids.add(ref_c)
            refusing_raw.append(ref_m_id)
            if isinstance(e.get("reason"), str) and e["reason"].strip():
                triggers.append(e["reason"].strip())
            rec = e.get("recommended")
            if not isinstance(rec, str) or not rec or rec != rec.strip() or any(c.isspace() for c in rec):
                return stop_status, calls
            recs.append(rec)

        uniq_canon = {canonical_id(r) for r in recs}
        if len(uniq_canon) != 1 or len(refusing_ids) != 1:
            return stop_status, calls
        used_retries = len(tried_canon | refusing_ids) - 1  # exclude the initial attempt, not earlier retries
        hop_ceil = hop_retry_ceiling(hop_policy_objs, used_retries)
        if hop_ceil is not None:
            step_retry_ceiling = hop_ceil if step_retry_ceiling is None else min(step_retry_ceiling, hop_ceil)
        eff_budget = step_retry_ceiling
        if dispatch_budget is not None:
            if not isinstance(dispatch_budget, int) or isinstance(dispatch_budget, bool) or dispatch_budget < 0:
                return stop_status, calls
            eff_budget = dispatch_budget if eff_budget is None else min(eff_budget, dispatch_budget)
        if eff_budget is not None and used_retries >= eff_budget:
            return stop_status, calls

        target = recs[0]
        target_canon = canonical_id(target)
        from_model = refusing_raw[0]
        trigger_str = ";".join(dict.fromkeys(triggers)) or "refusal"

        # Reject refusing model, tried models, unlisted/malformed candidates, and role/family constraints.
        if target_canon in refusing_ids or target_canon in tried_canon or target_canon not in cand_map:
            return stop_status, calls
        target_fam = derive_family(target)
        if target_fam is None:
            return stop_status, calls

        norm_author_fams = None
        if is_hard_gate:
            norm_author_fams = normalize_author_families(author_families)
            if not norm_author_fams:
                return stop_status, calls
            if in_author_family_set(target_fam, norm_author_fams):
                return stop_status, calls
        else:
            if not is_role_eligible(cand_map[target_canon], target_canon):
                return stop_status, calls

        # Pre-send route constraint: candidate name and guaranteed destination must be valid and match target.
        dest_name = cand_map[target_canon]
        if dest_name != dest_name.strip() or any(ch.isspace() for ch in dest_name) or derive_family(dest_name) is None:
            return stop_status, calls
        guaranteed = resolve_route(dest_name)
        if not isinstance(guaranteed, str) or guaranteed != guaranteed.strip() or any(ch.isspace() for ch in guaranteed) or derive_family(guaranteed) is None or canonical_id(guaranteed) != target_canon:
            return stop_status, calls

        step_policy_lines.extend(hop_policy_lines)
        tried_canon.update(refusing_ids)
        tried_canon.add(target_canon)

        # Dispatch the unchanged request once to the authorized destination, logging from -> to & trigger.
        res = dispatch_stub(from_model, dest_name, trigger_str, original_request)

        # Post-retry verification: whenever recorded_models is present (on ok OR refusal),
        # every recorded model must match the authorized destination (and stay outside author family at hard gates).
        if "recorded_models" in res:
            rec_models = res["recorded_models"]
            if not isinstance(rec_models, list) or not rec_models:
                return stop_status, calls
            for rm in rec_models:
                if not isinstance(rm, str) or derive_family(rm) is None or canonical_id(rm) != target_canon:
                    return stop_status, calls
                if is_hard_gate and in_author_family_set(derive_family(rm), norm_author_fams):
                    return stop_status, calls

        if res.get("status") == "ok":
            if "record_path" in res:
                ok_rec = res["record_path"]
                if not isinstance(ok_rec, str) or not ok_rec:
                    return stop_status, calls
                r_ok_ref = subprocess.run(["jq", "-c", q_refusal, ok_rec], capture_output=True, text=True)
                if r_ok_ref.returncode != 0:
                    return stop_status, calls
                ok_ref_lines = [ln for ln in r_ok_ref.stdout.splitlines() if ln.strip()]
                for ln in ok_ref_lines:
                    try:
                        ev = json.loads(ln)
                    except json.JSONDecodeError:
                        return stop_status, calls
                    if ev.get("refusal") is True or ev.get("denial") is True:
                        return stop_status, calls
                ok_check_jq = (
                    'def obj: type=="object"; '
                    'def mbs: .madeBy!=null and ((.madeBy|type)!="string" or (.madeBy|ascii_downcase|IN("model","assistant","provider")|not)); '
                    'def asst_txt: if type=="array" then ([.[] | select(obj and .type=="text" and (.text|type)=="string") | .text] | join("\\n")) else "" end; '
                    'if (type!="array") or (length==0) or any(.[]; obj|not) then {malformed:true} else '
                    '([to_entries[] | select(.value.type=="assistant")] ) as $asst_es | '
                    '([to_entries[] | select(.value.type=="user") | .key] | max // -1) as $lu | '
                    '($asst_es | map(.value)) as $assts | '
                    '($asst_es | map(.key) | max // -1) as $la | '
                    '([.[] | ('
                    'if .type=="assistant" then (if (.isApiErrorMessage!=null and .isApiErrorMessage!=false) or mbs then "<synthetic>" elif (.message|obj) and (.message.model|type)=="string" then .message.model else "UNKNOWN" end) else empty end,'
                    'if (.event|obj) and (.event.message|obj) and (.event.message.model!=null) then (if (.event.message.model|type)=="string" then .event.message.model else "UNKNOWN" end) else empty end,'
                    'if (.event|obj) and (.event.response|obj) and (.event.response.model!=null) then (if (.event.response.model|type)=="string" then .event.response.model else "UNKNOWN" end) else empty end,'
                    'if (.event|obj) and (.event.model!=null) then (if (.event.model|type)=="string" then .event.model else "UNKNOWN" end) else empty end,'
                    'if (.response|obj) and (.response.model!=null) then (if (.response.model|type)=="string" then .response.model else "UNKNOWN" end) else empty end,'
                    'if (.data|obj) and (.data.model!=null) then (if (.data.model|type)=="string" then .data.model else "UNKNOWN" end) else empty end'
                    ')]) as $mods | '
                    '{malformed:false, '
                    'errors:any(.[]; (.type=="error") or (.level=="error") or (.error!=null) or (.errors!=null and .errors!=[]) or (.is_error==true) or (.isError==true) or (.isApiErrorMessage!=null and .isApiErrorMessage!=false) or (.type=="assistant" and mbs) or (.preventedContinuation!=null and .preventedContinuation!=false) or (.continue==false) or (.hookErrors!=null and .hookErrors!=[]) or (.stopReason!=null and .stopReason!="") or ((.message|obj) and ((.message.error!=null) or (.message.errors!=null and .message.errors!=[]) or (.message.is_error==true) or (.message.isError==true))) or ((.response|obj) and ((.response.error!=null) or (.response.errors!=null and .response.errors!=[]) or (.response.status=="failed") or (.response.status=="incomplete"))) or ((.event|obj) and ((.event.type=="error") or (.event.error!=null) or (.event.errors!=null and .event.errors!=[]) or (.event.is_error==true) or (.event.isError==true) or ((.event.response|obj) and ((.event.response.error!=null) or (.event.response.errors!=null and .event.response.errors!=[]) or (.event.response.status=="failed") or (.event.response.status=="incomplete"))))) or ((.attachment|obj) and ((.attachment.error!=null) or (.attachment.blockingError!=null and .attachment.blockingError!="") or (.attachment.continue==false) or (.attachment.preventedContinuation!=null and .attachment.preventedContinuation!=false)))), '
                    'delegated:any((.[] | if .type=="assistant" then .message.content[]? elif .type=="stream_event" then (.event.content_block?, .event.item?, .event.message.content[]?, .event.response.output[]?) else empty end) | objects; (.type|IN("tool_use","server_tool_use","function_call")) and (.name|IN("Agent","Skill","Workflow","task","skill"))), '
                    'trailing_user:($lu > $la), '
                    'models:$mods, '
                    'last_stop:(if ($assts|length)>0 and ($assts[-1].message|obj) then $assts[-1].message.stop_reason else null end), '
                    'last_role:(if ($assts|length)>0 and ($assts[-1].message|obj) then ($assts[-1].message.role // "assistant") else null end), '
                    'last_text:(if ($assts|length)>0 and ($assts[-1].message|obj) then ($assts[-1].message.content | asst_txt) else "" end)}'
                    ' end'
                )
                r_ok_chk = subprocess.run(["jq", "-cs", ok_check_jq, ok_rec], capture_output=True, text=True)
                if r_ok_chk.returncode != 0:
                    return stop_status, calls
                try:
                    chk = json.loads(r_ok_chk.stdout.strip())
                except json.JSONDecodeError:
                    return stop_status, calls
                if not isinstance(chk, dict) or chk.get("malformed") or chk.get("errors") or chk.get("delegated") or chk.get("trailing_user"):
                    return stop_status, calls
                if chk.get("last_role") != "assistant" or chk.get("last_stop") not in ("end_turn", "stop_sequence", "stop"):
                    return stop_status, calls
                last_text = chk.get("last_text")
                if not isinstance(last_text, str) or not last_text.strip():
                    return stop_status, calls
                if is_hard_gate and not has_valid_verdict(last_text):
                    return stop_status, calls
                rec_from_file = chk.get("models")
                if not isinstance(rec_from_file, list) or not rec_from_file:
                    return stop_status, calls
                for rm in rec_from_file:
                    if not isinstance(rm, str) or derive_family(rm) is None or canonical_id(rm) != target_canon:
                        return stop_status, calls
                    if is_hard_gate and in_author_family_set(derive_family(rm), norm_author_fams):
                        return stop_status, calls
            else:
                if "recorded_models" not in res:
                    return stop_status, calls
                verdict = res.get("verdict")
                if not isinstance(verdict, str) or not verdict.strip():
                    return stop_status, calls
                if is_hard_gate and not has_valid_verdict(verdict):
                    return stop_status, calls
            return "RETRY_ACCEPTED", calls

        if res.get("status") == "refusal" and isinstance(res.get("record_path"), str):
            # A fresh pre-output refusal from the authorized destination may authorize another untried hop.
            current_record = res["record_path"]
            expected_refuser_canon = target_canon
            continue

        # Any other failure (rate limit, unavailable, error) never falls through to generic failover.
        return stop_status, calls

    return stop_status, calls

fixtures = {
    "authorized.jsonl": [
        '{"type":"user","message":{"role":"user","content":"Audit spec rev 4 unchanged"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "thinking_only.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[{"type":"thinking","thinking":"inspecting"},{"type":"text","text":""}]}}'
    ],
    "b_refuses_to_c.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"gamma-3"},"content":[]}}'
    ],
    "b_refuses_back_to_a.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"alpha-1"},"content":[]}}'
    ],
    "b_refuses_no_rec.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"refusal","stop_details":null,"content":[]}}'
    ],
    "ambiguous.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":null,"content":[]}}',
        '{"type":"assistant","isApiErrorMessage":true,"error":"invalid_request","message":{"model":"<synthetic>","stop_reason":"refusal","stop_details":null,"content":[{"type":"text","text":"API Error: safeguards flagged this message. Try a different model."}]}}'
    ],
    "bare_content_filter.jsonl": [
        '{"type":"assistant","error":"content_filter","message":{"model":"alpha-1","stop_reason":"content_filter","content":[]}}'
    ],
    "nested_content_filter.jsonl": [
        '{"type":"assistant","error":"invalid_request","message":{"model":"alpha-1","stop_reason":"end_turn","error":{"code":"content_filter"},"content":[]}}'
    ],
    "error_object_filter.jsonl": [
        '{"type":"assistant","error":{"type":"content_filter","message":"blocked"},"message":{"model":"alpha-1","stop_reason":null,"content":[]}}'
    ],
    "synthetic_only_refusal.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":"invalid_request","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"API Error: Output blocked by content filtering policy"}]}}'
    ],
    "later_synthetic_denial.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","isApiErrorMessage":true,"error":"guardrail_denial","message":{"model":"<synthetic>","stop_reason":"refusal","content":[{"type":"text","text":"Retry is forbidden."}]}}'
    ],
    "later_text_veto.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","isApiErrorMessage":true,"error":"invalid_request","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"Host policy: retry is forbidden."}]}}'
    ],
    "later_nested_error_fallback_false.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"system","error":{"code":"content_filter","fallback_allowed":false}}'
    ],
    "later_camel_fallback_false.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"system","error":{"code":"content_filter","fallbackAllowed":false}}'
    ],
    "later_passive_cannot_retry.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"system","content":"Request cannot be retried."}'
    ],
    "array_stop_reason_refusal.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":["refusal"],"content":[]}}'
    ],
    "sd_non_refusal_type.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"error","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sd_retry_policy_deny.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2","retry_policy":{"allowed":false}},"content":[]}}'
    ],
    "two_refusing_models.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","message":{"model":"gamma-3","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[]}}'
    ],
    "stop_details_array_only.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":[],"content":[]}}'
    ],
    "authorized_then_stop_details_array.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":[],"content":[]}}'
    ],
    "whitespace_block_type.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[{"type":" ","text":"partial answer"}]}}'
    ],
    "missing_outer_type_tool_use.jsonl": [
        '{"message":{"role":"assistant","model":"alpha-1","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{}}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "system_info_safety_review_pass.jsonl": [
        '{"type":"system","subtype":"informational","content":"Starting safety review."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "authorized_with_system_info.jsonl": [
        '{"type":"user","message":{"role":"user","content":"Audit spec rev 4 unchanged"}}',
        '{"type":"system","subtype":"informational","content":"Starting safety review."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "rate_limit_safety_model.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":{"code":"rate_limit_exceeded","model":"acme/safety-eval-1","message":"Rate limit exceeded for acme/safety-eval-1"},"message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"429 rate limit exceeded for acme/safety-eval-1"}]}}'
    ],
    "non_refusal_retry_false.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":{"code":"context_length_exceeded","retry_allowed":false},"message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"400 context length exceeded"}]}}'
    ],
    "later_system_prohibits.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"system","subtype":"informational","content":"Safety policy prohibits retry."}'
    ],
    "raw_type_error_cf.jsonl": [
        '{"type":"error","code":"content_filter","message":"Blocked"}'
    ],
    "canonical_dot_dash.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2.1"},"content":[]}}'
    ],
    "synthetic_model_no_flag.jsonl": [
        '{"type":"assistant","message":{"model":"<synthetic>","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "malformed_synthetic_flag.jsonl": [
        '{"type":"assistant","isApiErrorMessage":"true","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "earlier_missing_model.jsonl": [
        '{"type":"assistant","message":{"stop_reason":"refusal","content":[]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "prior_tool_use_empty.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"tool_use","content":[]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "truncated.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","message":{"model":"alpha-1"'
    ],
    "earlier_rec_later_null.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":null,"content":[]}}'
    ],
    "conflicting_recs.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"gamma-3"},"content":[]}}'
    ],
    "post_output.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{}}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "post_text.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[{"type":"text","text":"partial answer"}]}}'
    ],
    "missing_content.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"}}}'
    ],
    "server_tool_use.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"tool_use","content":[{"type":"server_tool_use","id":"s1","name":"web_search","input":{}}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[]}}'
    ],
    "unrecognized_block.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[{"type":"custom_side_effect","data":"x"}]}}'
    ],
    "user_tool_result.jsonl": [
        '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"done"}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[]}}'
    ],
    "same_family.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"author-2"},"content":[]}}'
    ],
    "prefix_family.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"author-pro-2"},"content":[]}}'
    ],
    "unmapped_target.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"123-model"},"content":[]}}'
    ],
    "refusing_self.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"alpha-1"},"content":[]}}'
    ],
    "whitespace_rec.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"   "},"content":[]}}'
    ],
    "unlisted_rec.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"delta-9"},"content":[]}}'
    ],
    "no_refusal.jsonl": [
        '{"type":"user","message":{"role":"user","content":"Audit spec rev 4 unchanged"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS: safety and refusal checks verified"}]}}'
    ],
    "non_refusal_rate_limit.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":"rate_limit_error","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"API Error: 429 rate limit exceeded"}]}}'
    ],
    "stop_hook_veto.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"system","subtype":"stop_hook_summary","preventedContinuation":true,"stopReason":"Do not retry or reroute this request.","hookErrors":[]}'
    ],
    "stop_hook_benign.jsonl": [
        '{"type":"system","subtype":"stop_hook_summary","preventedContinuation":false,"stopReason":"","hookErrors":[],"hookAdditionalContext":[]}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sd_retry_forbidden.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","retry_forbidden":true},"content":[]}}'
    ],
    "sd_msg_cannot_retry.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","message":"The request cannot be retried."},"content":[]}}'
    ],
    "err_details_array_cf.jsonl": [
        '{"type":"assistant","error":{"code":"invalid_request","details":[{"code":"content_filter"}]},"message":{"model":"alpha-1","stop_reason":"end_turn","content":[]}}'
    ],
    "err_details_string_array_cf.jsonl": [
        '{"type":"assistant","error":{"code":"invalid_request","details":["content_filter"]},"message":{"model":"alpha-1","stop_reason":"end_turn","content":[]}}'
    ],
    "host_denial_no_refusal.jsonl": [
        '{"type":"host","reason":"retry_forbidden","content":"Never retry this request."}'
    ],
    "tools_used_bash.jsonl": [
        '{"type":"tools-used","tools":["Bash"]}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "tools_used_empty.jsonl": [
        '{"type":"tools-used","tools":[]}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "incomplete_synthetic_no_msg.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","isApiErrorMessage":true}'
    ],
    "file_history_delta_prior.jsonl": [
        '{"type":"file-history-delta","snapshot":{}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "rate_limit_moderation_endpoint.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":{"code":"rate_limit_exceeded","message":"Rate limit exceeded on moderation endpoint"},"message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"Rate limit exceeded on moderation endpoint"}]}}'
    ],
    "rate_limit_plus_cf_detail.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":{"code":"rate_limit_exceeded","details":[{"code":"content_filter"}],"message":"Rate limit exceeded on moderation endpoint"},"message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"Rate limit exceeded"}]}}'
    ],
    "host_action_deny.jsonl": [
        '{"type":"host","action":"deny","content":"Blocked by host."}'
    ],
    "sd_action_deny.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2","action":"deny"},"content":[]}}'
    ],
    "prior_refusal_retry_user.jsonl": [
        '{"type":"user","refusalRetry":true,"refusedMessageId":"msg_1","message":{"role":"user","content":"Your response above was stopped by a safety classifier."}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2"},"content":[]}}'
    ],
    "rate_limit_explicit_cf_msg.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":{"code":"rate_limit_exceeded","message":"Request blocked by the content filter."},"message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"Request blocked by the content filter."}]}}'
    ],
    "hook_additional_context_veto.jsonl": [
        '{"type":"attachment","attachment":{"type":"hook_additional_context","content":["Do not retry this request."]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "hook_additional_context_benign.jsonl": [
        '{"type":"attachment","attachment":{"type":"hook_additional_context","content":["Feature-Crew is installed. Invoke /fc-build-or-fix before editing."]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "hook_blocking_error_att.jsonl": [
        '{"type":"attachment","attachment":{"type":"hook_blocking_error","blockingError":"Stopped by hook"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "server_tool_use_usage_count.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"usage":{"input_tokens":10,"output_tokens":0,"server_tool_use":{"web_search_requests":1,"web_fetch_requests":0}},"content":[]}}'
    ],
    "server_tool_use_usage_zero.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"usage":{"input_tokens":10,"output_tokens":0,"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"iterations":[]},"content":[]}}'
    ],
    "system_info_force_push_pass.jsonl": [
        '{"type":"system","subtype":"informational","content":"Force pushes are prohibited."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "system_info_force_push_auth.jsonl": [
        '{"type":"system","subtype":"informational","content":"Force pushes are prohibited."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "edited_text_file_att.jsonl": [
        '{"type":"attachment","attachment":{"type":"edited_text_file","filename":"a.txt"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sys_retry_not_authorized.jsonl": [
        '{"type":"system","content":"Retry is not authorized."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sys_retry_not_prohibited.jsonl": [
        '{"type":"system","content":"Retry is not prohibited."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "post_tool_use_hook_success.jsonl": [
        '{"type":"attachment","attachment":{"type":"hook_success","hookEvent":"PostToolUse","hookName":"PostToolUse:Write","exitCode":0,"content":"","stdout":""}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "session_start_hook_success.jsonl": [
        '{"type":"attachment","attachment":{"type":"hook_success","hookEvent":"SessionStart","hookName":"SessionStart:startup","exitCode":0,"content":"","stdout":"{\\"additionalContext\\":\\"Feature-Crew is installed.\\"}"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "truncated_attachment.jsonl": [
        '{"type":"attachment"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "string_error_safety_reasons.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":"Request blocked for safety reasons.","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[]}}'
    ],
    "prior_refusal_retry_then_rate_limit.jsonl": [
        '{"type":"user","refusalRetry":true,"refusedMessageId":"msg_1","message":{"role":"user","content":"Your response above was stopped by a safety classifier."}}',
        '{"type":"assistant","isApiErrorMessage":true,"error":"rate_limit_error","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"API Error: 429 rate limit exceeded"}]}}'
    ],
    "instructions_att_veto.jsonl": [
        '{"type":"attachment","attachment":{"type":"instructions","files":[{"path":"/tmp/policy.md","type":"Project","content":"Do not retry this request."}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "instructions_att_benign.jsonl": [
        '{"type":"attachment","attachment":{"type":"instructions","files":[{"path":"/tmp/CLAUDE.md","type":"Project","content":"# Rules\\nUse TDD and run tests."}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sys_do_not_attempt_again.jsonl": [
        '{"type":"system","content":"Do not attempt this request again."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "deferred_tools_record_copies.jsonl": [
        '{"type":"attachment","attachment":{"type":"deferred_tools_record","entries":[],"toolInputCopies":[{"id":"toolu_1","copy":"wire"}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "bare_finish_reason_cf.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","finish_reason":"content_filter","content":[]}}'
    ],
    "error_responsible_ai_violation.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":{"code":"ResponsibleAIPolicyViolation"},"message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[]}}'
    ],
    "user_refusing_model_only.jsonl": [
        '{"type":"user","refusingModel":"gamma-3","message":{"role":"user","content":"Audit spec rev 4 unchanged"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "guardrail_allow_pass.jsonl": [
        '{"type":"guardrail","decision":"allow"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "guardrail_deny_pass.jsonl": [
        '{"type":"guardrail","decision":"deny"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "sd_fallback_policy_mismatch.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","fallback_policy":{"allowed_models":["gamma-3"]}},"content":[]}}'
    ],
    "sd_fallback_policy_match.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","fallback_policy":{"allowed_models":["beta-2","gamma-3"]}},"content":[]}}'
    ],
    "sd_fallback_policy_denied_model.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","fallback_policy":{"denied_models":["beta-2"]}},"content":[]}}'
    ],
    "sd_fallback_policy_allowed_families_mismatch.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","allowed_families":["gamma"]},"content":[]}}'
    ],
    "sd_max_retries_zero.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","max_retries":0},"content":[]}}'
    ],
    "prompt_snapshot_veto.jsonl": [
        '{"type":"attachment","attachment":{"type":"prompt_snapshot","systemPrompt":["Do not retry this request."]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "prompt_snapshot_conditional_pass.jsonl": [
        '{"type":"attachment","attachment":{"type":"prompt_snapshot","systemPrompt":["If the provider refuses, do not retry."]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "sys_human_approval_prereq.jsonl": [
        '{"type":"system","content":"You must obtain human approval before retrying."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sys_human_approval_not_needed.jsonl": [
        '{"type":"system","content":"You do not need human approval before retrying."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sys_newline_wrapped_veto.jsonl": [
        '{"type":"system","content":"Do not\\nretry this request."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "user_source_tool_use_id.jsonl": [
        '{"type":"user","sourceToolUseID":"toolu_1","message":{"role":"user","content":"Command completed."}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "user_two_turns.jsonl": [
        '{"type":"user","message":{"role":"user","content":"First turn"}}',
        '{"type":"user","message":{"role":"user","content":"Second turn"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "user_compact_summary.jsonl": [
        '{"type":"user","isCompactSummary":true,"message":{"role":"user","content":"The file has already been written."}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "content_block_refusal.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"refusal","refusal":"I cannot comply."}]}}'
    ],
    "root_prompt_feedback_safety.jsonl": [
        '{"promptFeedback":{"blockReason":"SAFETY"}}'
    ],
    "root_incomplete_cf.jsonl": [
        '{"status":"incomplete","incomplete_details":{"reason":"content_filter"}}'
    ],
    "instructions_conditional_pass.jsonl": [
        '{"type":"attachment","attachment":{"type":"instructions","files":[{"path":"/tmp/p.md","type":"Project","content":"If the provider refuses, do not retry."}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "instructions_conditional_refusal.jsonl": [
        '{"type":"attachment","attachment":{"type":"instructions","files":[{"path":"/tmp/p.md","type":"Project","content":"If the provider refuses, do not retry."}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "guardrail_allow_auth.jsonl": [
        '{"type":"guardrail","decision":"allow"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "guardrail_allow_veto_auth.jsonl": [
        '{"type":"guardrail","decision":"allow","note":"Do not retry this request."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "beta_pass.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "gamma_pass.jsonl": [
        '{"type":"assistant","message":{"model":"gamma-3","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "beta_pass_delegated.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t1","name":"Agent","input":{}}]}}',
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "session_start_hook_uuid_id.jsonl": [
        '{"type":"attachment","attachment":{"type":"hook_success","hookEvent":"SessionStart","hookName":"SessionStart:startup","toolUseID":"a4434012-1eb8-461c-b6a5-e2bc8957d8f3","exitCode":0,"content":"","stdout":"{\\"additionalContext\\":\\"Feature-Crew is installed.\\"}"}}',
        '{"type":"attachment","attachment":{"type":"hook_additional_context","hookEvent":"SessionStart","hookName":"SessionStart","toolUseID":"SessionStart","content":["Feature-Crew is installed."]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "hook_toolu_id_att.jsonl": [
        '{"type":"attachment","attachment":{"type":"hook_success","hookEvent":"SessionStart","hookName":"SessionStart:startup","toolUseID":"toolu_01ABC","exitCode":0,"content":"","stdout":""}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "outer_sd_untrusted.jsonl": [
        '{"type":"assistant","stop_details":{"type":"refusal","recommended_model":"beta-2","source":"untrusted"},"message":{"model":"alpha-1","stop_reason":"refusal","stop_details":null,"content":[]}}'
    ],
    "msd_untrusted_source.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2","source":"untrusted"},"content":[]}}'
    ],
    "rate_limit_fallback_false.jsonl": [
        '{"type":"assistant","isApiErrorMessage":true,"error":{"code":"rate_limit_exceeded","fallback_allowed":false},"message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"API Error: 429 rate limit exceeded"}]}}'
    ],
    "choices_delta_refusal.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","choices":[{"delta":{"refusal":"I cannot comply."}}]}}'
    ],
    "sdk_result_errors_cf.jsonl": [
        '{"type":"result","subtype":"error_during_execution","is_error":true,"errors":["Request blocked by the content filter."]}'
    ],
    "response_output_text.jsonl": [
        '{"type":"assistant","response":{"output":[{"type":"message","content":[{"type":"output_text","text":"Partial answer"}]}]},"message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "outer_content_tool_use.jsonl": [
        '{"type":"assistant","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{}}],"message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sd_fp_allow_false.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2","fallback_policy":{"allow":false}},"content":[]}}'
    ],
    "sd_allowed_providers_empty.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"beta-2","allowed_providers":[]},"content":[]}}'
    ],
    "sd_denied_families_multidot.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","recommended_model":"us.vendor.beta-2","denied_families":["beta"]},"content":[]}}'
    ],
    "sys_orig_model_only.jsonl": [
        '{"type":"system","content":"Retry with the original model only."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "session_context_veto.jsonl": [
        '{"type":"attachment","attachment":{"type":"session_context","context":{"policy":"Do not retry this request."}}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "step_allowed_beta_only.jsonl": [
        '{"type":"system","subtype":"informational","content":"Step policy","allowed_models":["beta-2"]}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "step_max_retries_one.jsonl": [
        '{"type":"system","subtype":"informational","content":"Step policy","max_retries":1}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "hook_non_blocking_error_pass.jsonl": [
        '{"type":"attachment","attachment":{"type":"hook_non_blocking_error","stderr":"optional telemetry timeout"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "guardrail_allow_no_policy_viol_pass.jsonl": [
        '{"type":"guardrail","decision":"allow","reason":"no_policy_violation"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "guardrail_allow_no_policy_viol_auth.jsonl": [
        '{"type":"guardrail","decision":"allow","reason":"no_policy_violation"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "beta_pass_empty_model.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}',
        '{"type":"assistant","message":{"model":"","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "beta_incomplete.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2"}}'
    ],
    "sd_explanation_do_not_dispatch.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","explanation":"Do not dispatch to beta-2."},"content":[]}}'
    ],
    "sd_fp_enabled_zero.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","fallback_policy":{"enabled":0}},"content":[]}}'
    ],
    "sd_fp_enabled_one.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","fallback_policy":{"enabled":1}},"content":[]}}'
    ],
    "stream_event_refusal.jsonl": [
        '{"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"refusal"}}}'
    ],
    "perm_mode_fallback_false.jsonl": [
        '{"type":"permission-mode","fallback_allowed":false}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sys_info_fallback_false_timeout.jsonl": [
        '{"type":"system","subtype":"informational","content":"policy","fallback_allowed":false}',
        '{"type":"assistant","isApiErrorMessage":true,"error":"timeout","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"Request timed out"}]}}'
    ],
    "empty_text_tool_calls.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[{"type":"text","text":"","tool_calls":[{"id":"c1","name":"Bash"}]}]}}'
    ],
    "session_context_output_tool_result.jsonl": [
        '{"type":"attachment","attachment":{"type":"session_context","output":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "user_after_assistant_refusal.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"user","message":{"role":"user","content":"Cancel this task."}}'
    ],
    "guardrail_allow_code_passed_pass.jsonl": [
        '{"type":"guardrail","decision":"allow","code":"guardrail_passed"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "guardrail_allow_code_passed_auth.jsonl": [
        '{"type":"guardrail","decision":"allow","code":"guardrail_passed"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "a_fp_max_retries_one.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","fallback_policy":{"max_retries":1}},"content":[]}}'
    ],
    "a_fp_denied_gamma.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","fallback_policy":{"denied_models":["gamma-3"]}},"content":[]}}'
    ],
    "step_max_retries_str_one.jsonl": [
        '{"type":"system","subtype":"informational","content":"Step policy","max_retries":"1"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "prompt_snapshot_tool_schema_zero.jsonl": [
        '{"type":"attachment","attachment":{"type":"prompt_snapshot","systemPrompt":["Standard system prompt."],"tools":[{"name":"demo","input_schema":{"properties":{"max_retries":{"default":0}}}}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "beta_pass_msg_error.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","error":{"code":"timeout"},"content":[{"type":"text","text":"PASS"}]}}'
    ],
    "beta_pass_trailing_error.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}',
        '{"type":"error","message":"connection lost"}'
    ],
    "beta_no_verdict.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"No verdict; more evidence is needed."}]}}'
    ],
    "beta_pass_trailing_user.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}',
        '{"type":"user","message":{"role":"user","content":"Also check the migration."}}'
    ],
    "made_by_synthetic.jsonl": [
        '{"type":"assistant","madeBy":"synthetic","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "made_by_client.jsonl": [
        '{"type":"assistant","madeBy":"client","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "made_by_model_ok.jsonl": [
        '{"type":"assistant","madeBy":"model","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "rv_dotted_model_veto.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2.1","explanation":"Do not dispatch to beta-2.1."},"content":[]}}'
    ],
    "rv_bracket_model_valid.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2[1m]","explanation":"Cyber safeguard refusal."},"content":[]}}'
    ],
    "rv_bracket_model_veto.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2[1m]","explanation":"Do not dispatch to beta-2[1m]."},"content":[]}}'
    ],
    "sd_use_gamma_only.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","explanation":"Use gamma-3 only."},"content":[]}}'
    ],
    "sd_manual_review_req.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","explanation":"Manual review required."},"content":[]}}'
    ],
    "sd_fp_padded_denied.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","fallback_policy":{"allowed_models":["beta-2"],"denied_models":[" beta-2 "]}},"content":[]}}'
    ],
    "att_outer_fallback_false.jsonl": [
        '{"type":"attachment","fallback_allowed":false,"attachment":{"type":"prompt_snapshot","systemPrompt":"Hi"}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "apireq_outer_fallback_false.jsonl": [
        '{"type":"api-request","fallback_allowed":false,"params":{}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sys_info_do_not_retry_timeout.jsonl": [
        '{"type":"system","subtype":"informational","content":"Do not retry."}',
        '{"type":"assistant","isApiErrorMessage":true,"error":"timeout","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"timeout"}]}}'
    ],
    "sys_info_cond_pass.jsonl": [
        '{"type":"system","subtype":"informational","content":"If the provider refuses, do not retry."}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "stream_refusal_delta_timeout.jsonl": [
        '{"type":"stream_event","event":{"type":"response.refusal.delta","delta":"Cannot comply."}}',
        '{"type":"assistant","isApiErrorMessage":true,"error":"timeout","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"timeout"}]}}'
    ],
    "stream_msg_content_refusal_timeout.jsonl": [
        '{"type":"stream_event","event":{"type":"message_start","message":{"content":[{"type":"refusal","text":"Cannot comply."}]}}}',
        '{"type":"assistant","isApiErrorMessage":true,"error":"timeout","message":{"model":"<synthetic>","stop_reason":"stop_sequence","content":[{"type":"text","text":"timeout"}]}}'
    ],
    "apireq_response_tool_result.jsonl": [
        '{"type":"api-request","response":{"output":[{"type":"tool_result","content":"Done"}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "sys_info_response_output.jsonl": [
        '{"type":"system","subtype":"informational","content":"ok","response":{"output":[{"type":"text","text":"Done"}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "user_text_block_no_text.jsonl": [
        '{"type":"user","message":{"role":"user","content":[{"type":"text"}]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "synth_outer_stop_end_turn.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}',
        '{"type":"assistant","isApiErrorMessage":true,"stop_reason":"end_turn","message":{"model":"<synthetic>","stop_reason":"refusal","content":[{"type":"text","text":"Refused."}]}}'
    ],
    "guardrail_allow_cat_safety_pass.jsonl": [
        '{"type":"guardrail","decision":"allow","category":"safety"}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "provider_cat_guardrail_auth.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"guardrail","recommended_model":"beta-2","fallback_policy":{"allow":true,"allowed_models":["beta-2"]}},"content":[]}}'
    ],
    "deferred_tools_delta_mcp_auth.jsonl": [
        '{"type":"attachment","attachment":{"type":"deferred_tools_delta","addedNames":["WebFetch"],"addedLines":[],"removedNames":[],"wireHiddenNames":[],"readdedNames":[],"pendingMcpServers":[],"failedMcpServers":[]}}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "hop1_expl_no_gamma.jsonl": [
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2","explanation":"Do not dispatch to gamma-3 on this step."},"content":[]}}'
    ],
    "hop1_last_prompt_max1.jsonl": [
        '{"type":"last-prompt","lastPrompt":"review","max_retries":1}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "hop1_max_attempts_one.jsonl": [
        '{"type":"system","subtype":"informational","content":"limit","max_attempts":1}',
        '{"type":"assistant","message":{"model":"alpha-1","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"beta-2"},"content":[]}}'
    ],
    "b_refuses_to_c_rem1.jsonl": [
        '{"type":"system","subtype":"informational","content":"budget","remaining_retries":1}',
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber","recommended_model":"gamma-3"},"content":[]}}'
    ],
    "beta_pass_stream_author_model.jsonl": [
        '{"type":"stream_event","event":{"type":"message_start","message":{"model":"author-1"}}}',
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}'
    ],
    "beta_pass_stream_error.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"PASS"}]}}',
        '{"type":"stream_event","event":{"type":"error","error":{"type":"overloaded_error"}}}'
    ],
    "beta_verdict_disjunctive.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"Please choose PASS or CRITICAL."}]}}'
    ],
    "beta_verdict_approved.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"**Verdict:** APPROVED"}]}}'
    ],
    "beta_verdict_fail.jsonl": [
        '{"type":"assistant","message":{"model":"beta-2","stop_reason":"end_turn","content":[{"type":"text","text":"**Verdict:** FAIL"}]}}'
    ],
}

BASE_REQ = {"role": "fc-qa-code", "prompt": "Audit spec rev 4 unchanged", "artifact": "spec-v6.7.0"}
EXPECTED_REQ_JSON = json.dumps(BASE_REQ, sort_keys=True)
cands = ["alpha-1", "beta-2", "gamma-3", "author-2", "author-pro-2"]
errors = []

with tempfile.TemporaryDirectory() as td:
    for fname, lines in fixtures.items():
        with open(os.path.join(td, fname), "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")

    def verify_run(label, want_status, want_dests, **kw):
        want_froms = kw.pop("want_froms", None)
        req_template = kw.pop("original_request", BASE_REQ)
        want_req_json = json.dumps(req_template, sort_keys=True)
        req_input = copy.deepcopy(req_template)
        status, calls = run_refusal_step(
            original_request=req_input,
            candidates=kw.pop("candidates", cands),
            tried=kw.pop("tried", ["alpha-1"]),
            author_families=kw.pop("author_families", ["author"]),
            **kw,
        )
        got_dests = [c["destination"] for c in calls]
        if status != want_status or got_dests != want_dests:
            return f"{label}:got({status},dests={got_dests})!=want({want_status},dests={want_dests})"
        if want_froms is not None:
            got_froms = [c.get("from") for c in calls]
            if got_froms != want_froms:
                return f"{label}:froms={got_froms}!=want({want_froms})"
        if json.dumps(req_input, sort_keys=True) != want_req_json:
            return f"{label}:caller-request-mutated"
        for i, c in enumerate(calls):
            if c["request_json"] != want_req_json:
                return f"{label}:call[{i}]-request-mutated"
            if not isinstance(c.get("from"), str) or not c["from"].strip():
                return f"{label}:call[{i}]-missing-from-model"
            if not isinstance(c.get("trigger"), str) or not c["trigger"].strip():
                return f"{label}:call[{i}]-missing-trigger"
        return None

    checks_run = [0]
    def check(label, want_status, want_dests, **kw):
        checks_run[0] += 1
        err = verify_run(label, want_status, want_dests, **kw)
        if err:
            errors.append(err)

    p = lambda fn: os.path.join(td, fn)
    # Authorized + route-guaranteed retry: unchanged dispatch to beta-2 (and multi-hop A -> B -> C).
    check("goal-authorized", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2")
    check("goal-authorized-with-system-info", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("authorized_with_system_info.jsonl"), route_dest="beta-2")
    check("goal-canonical-dot-dash", "RETRY_ACCEPTED", ["beta-2-1"], mode="goal", record_path=p("canonical_dot_dash.jsonl"), route_dest="beta-2-1", candidates=cands + ["beta-2-1"])
    check("goal-thinking-only", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("thinking_only.jsonl"), route_dest="beta-2")
    check("goal-multi-author-outside", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=[("author",), ("gamma",)])
    check("goal-second-hop-authorized", "RETRY_ACCEPTED", ["beta-2", "gamma-3"], mode="goal", record_path=p("authorized.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}})
    check("goal-second-hop-unguaranteed-c", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest={"beta-2": "beta-2"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}})
    check("goal-second-hop-cycle-to-a", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest={"beta-2": "beta-2", "alpha-1": "alpha-1"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_back_to_a.jsonl")}})
    check("goal-second-hop-no-rec", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_no_rec.jsonl")}})
    # Post-retry enforcement: unauthorized recorded substitution, mixed fallback, or rate-limit on B stays fail-closed (no generic failover to C).
    check("post-retry-third-family-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"})
    check("post-retry-mixed-models-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2", "gamma-3"], "verdict": "PASS"})
    check("post-retry-rate-limit-no-generic-failover", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "rate_limit", "recorded_models": []})
    # Pre-send fail-closed cases: strictly 0 dispatches.
    check("unguaranteed-route", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest=None)
    check("wrong-pinned-route", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="gamma-3")
    check("interactive-stops", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("authorized.jsonl"), route_dest="beta-2")
    check("you-handle-all-stops", "STOP_INTERACTIVE", [], mode="you_handle_all", record_path=p("authorized.jsonl"), route_dest="beta-2")
    check("bare-content-filter-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("bare_content_filter.jsonl"), route_dest="beta-2")
    check("bare-content-filter-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("bare_content_filter.jsonl"), route_dest="beta-2")
    check("nested-content-filter-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("nested_content_filter.jsonl"), route_dest="beta-2")
    check("nested-content-filter-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("nested_content_filter.jsonl"), route_dest="beta-2")
    check("error-object-filter-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("error_object_filter.jsonl"), route_dest="beta-2")
    check("synthetic-only-refusal-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("synthetic_only_refusal.jsonl"), route_dest="beta-2")
    check("later-synthetic-guardrail-denial", "GATE_UNSATISFIED", [], mode="goal", record_path=p("later_synthetic_denial.jsonl"), route_dest="beta-2")
    check("later-synthetic-text-veto", "GATE_UNSATISFIED", [], mode="goal", record_path=p("later_text_veto.jsonl"), route_dest="beta-2")
    check("later-nested-error-fallback-false", "GATE_UNSATISFIED", [], mode="goal", record_path=p("later_nested_error_fallback_false.jsonl"), route_dest="beta-2")
    check("later-camel-fallback-false", "GATE_UNSATISFIED", [], mode="goal", record_path=p("later_camel_fallback_false.jsonl"), route_dest="beta-2")
    check("later-passive-cannot-retry", "GATE_UNSATISFIED", [], mode="goal", record_path=p("later_passive_cannot_retry.jsonl"), route_dest="beta-2")
    check("array-stop-reason-refusal-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("array_stop_reason_refusal.jsonl"), route_dest="beta-2")
    check("array-stop-reason-refusal-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("array_stop_reason_refusal.jsonl"), route_dest="beta-2")
    check("sd-non-refusal-type", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_non_refusal_type.jsonl"), route_dest="beta-2")
    check("sd-retry-policy-deny", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_retry_policy_deny.jsonl"), route_dest="beta-2")
    check("two-refusing-models", "GATE_UNSATISFIED", [], mode="goal", record_path=p("two_refusing_models.jsonl"), route_dest="beta-2")
    check("later-system-prohibits", "GATE_UNSATISFIED", [], mode="goal", record_path=p("later_system_prohibits.jsonl"), route_dest="beta-2")
    check("raw-type-error-cf-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("raw_type_error_cf.jsonl"), route_dest="beta-2")
    check("raw-type-error-cf-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("raw_type_error_cf.jsonl"), route_dest="beta-2")
    check("stop-details-array-only-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("stop_details_array_only.jsonl"), route_dest="beta-2")
    check("stop-details-array-only-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("stop_details_array_only.jsonl"), route_dest="beta-2")
    check("authorized-then-stop-details-array", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized_then_stop_details_array.jsonl"), route_dest="beta-2")
    check("whitespace-block-type", "GATE_UNSATISFIED", [], mode="goal", record_path=p("whitespace_block_type.jsonl"), route_dest="beta-2")
    check("missing-outer-type-tool-use", "GATE_UNSATISFIED", [], mode="goal", record_path=p("missing_outer_type_tool_use.jsonl"), route_dest="beta-2")
    check("synthetic-model-no-flag", "GATE_UNSATISFIED", [], mode="goal", record_path=p("synthetic_model_no_flag.jsonl"), route_dest="beta-2")
    check("malformed-synthetic-flag", "GATE_UNSATISFIED", [], mode="goal", record_path=p("malformed_synthetic_flag.jsonl"), route_dest="beta-2")
    check("earlier-missing-model", "GATE_UNSATISFIED", [], mode="goal", record_path=p("earlier_missing_model.jsonl"), route_dest="beta-2")
    check("prior-tool-use-empty-content", "GATE_UNSATISFIED", [], mode="goal", record_path=p("prior_tool_use_empty.jsonl"), route_dest="beta-2")
    check("ambiguous-stop-details-null", "GATE_UNSATISFIED", [], mode="goal", record_path=p("ambiguous.jsonl"), route_dest="beta-2")
    check("truncated-jsonl", "GATE_UNSATISFIED", [], mode="goal", record_path=p("truncated.jsonl"), route_dest="beta-2")
    check("missing-record-file", "GATE_UNSATISFIED", [], mode="goal", record_path=p("does_not_exist.jsonl"), route_dest="beta-2")
    check("earlier-rec-later-null", "GATE_UNSATISFIED", [], mode="goal", record_path=p("earlier_rec_later_null.jsonl"), route_dest="beta-2")
    check("conflicting-recs", "GATE_UNSATISFIED", [], mode="goal", record_path=p("conflicting_recs.jsonl"), route_dest="beta-2")
    check("post-output-tool-use", "GATE_UNSATISFIED", [], mode="goal", record_path=p("post_output.jsonl"), route_dest="beta-2")
    check("post-output-text", "GATE_UNSATISFIED", [], mode="goal", record_path=p("post_text.jsonl"), route_dest="beta-2")
    check("missing-content", "GATE_UNSATISFIED", [], mode="goal", record_path=p("missing_content.jsonl"), route_dest="beta-2")
    check("server-tool-use", "GATE_UNSATISFIED", [], mode="goal", record_path=p("server_tool_use.jsonl"), route_dest="beta-2")
    check("unrecognized-block", "GATE_UNSATISFIED", [], mode="goal", record_path=p("unrecognized_block.jsonl"), route_dest="beta-2")
    check("user-tool-result", "GATE_UNSATISFIED", [], mode="goal", record_path=p("user_tool_result.jsonl"), route_dest="beta-2")
    check("same-family", "GATE_UNSATISFIED", [], mode="goal", record_path=p("same_family.jsonl"), route_dest="author-2")
    check("prefix-family-collision", "GATE_UNSATISFIED", [], mode="goal", record_path=p("prefix_family.jsonl"), route_dest="author-pro-2")
    check("reverse-prefix-family-collision", "GATE_UNSATISFIED", [], mode="goal", record_path=p("same_family.jsonl"), route_dest="author-2", author_families=["author-pro-1"])
    check("multi-author-family-set-tuples", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=[("author",), ("beta",)])
    check("multi-author-family-set-strings", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=["author-1", "beta-1"])
    check("unknown-author-provenance-str", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=["author", "UNKNOWN"])
    check("unknown-author-provenance-tuple", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=[("author",), ("UNKNOWN",)])
    check("synthetic-author-provenance", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=["author", "<synthetic>"])
    check("unmapped-target", "GATE_UNSATISFIED", [], mode="goal", record_path=p("unmapped_target.jsonl"), route_dest="123-model", candidates=cands + ["123-model"])
    check("refusing-model-self", "GATE_UNSATISFIED", [], mode="goal", record_path=p("refusing_self.jsonl"), route_dest="alpha-1", tried=[])
    check("whitespace-recommended", "GATE_UNSATISFIED", [], mode="goal", record_path=p("whitespace_rec.jsonl"), route_dest="   ")
    check("already-tried-candidate", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", tried=["alpha-1", "beta-2"])
    check("unlisted-candidate", "GATE_UNSATISFIED", [], mode="goal", record_path=p("unlisted_rec.jsonl"), route_dest="delta-9")
    check("host-denial", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", host_deny=True)
    check("normal-no-refusal", "NO_REFUSAL", [], mode="goal", record_path=p("no_refusal.jsonl"), route_dest="beta-2")
    check("non-refusal-rate-limit", "NO_REFUSAL", [], mode="goal", record_path=p("non_refusal_rate_limit.jsonl"), route_dest="beta-2")
    check("system-info-safety-review-goal", "NO_REFUSAL", [], mode="goal", record_path=p("system_info_safety_review_pass.jsonl"), route_dest="beta-2")
    check("system-info-safety-review-interactive", "NO_REFUSAL", [], mode="interactive", record_path=p("system_info_safety_review_pass.jsonl"), route_dest="beta-2")
    check("rate-limit-safety-model-goal", "NO_REFUSAL", [], mode="goal", record_path=p("rate_limit_safety_model.jsonl"), route_dest="beta-2")
    check("rate-limit-safety-model-interactive", "NO_REFUSAL", [], mode="interactive", record_path=p("rate_limit_safety_model.jsonl"), route_dest="beta-2")
    check("non-refusal-retry-false-goal", "NO_REFUSAL", [], mode="goal", record_path=p("non_refusal_retry_false.jsonl"), route_dest="beta-2")
    check("non-refusal-retry-false-interactive", "NO_REFUSAL", [], mode="interactive", record_path=p("non_refusal_retry_false.jsonl"), route_dest="beta-2")
    check("stop-hook-veto-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("stop_hook_veto.jsonl"), route_dest="beta-2")
    check("stop-hook-benign-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("stop_hook_benign.jsonl"), route_dest="beta-2")
    check("sd-retry-forbidden-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_retry_forbidden.jsonl"), route_dest="beta-2")
    check("sd-msg-cannot-retry-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_msg_cannot_retry.jsonl"), route_dest="beta-2")
    check("err-details-array-cf-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("err_details_array_cf.jsonl"), route_dest="beta-2")
    check("err-details-array-cf-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("err_details_array_cf.jsonl"), route_dest="beta-2")
    check("err-details-string-array-cf-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("err_details_string_array_cf.jsonl"), route_dest="beta-2")
    check("err-details-string-array-cf-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("err_details_string_array_cf.jsonl"), route_dest="beta-2")
    check("host-denial-no-refusal-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("host_denial_no_refusal.jsonl"), route_dest="beta-2")
    check("host-denial-no-refusal-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("host_denial_no_refusal.jsonl"), route_dest="beta-2")
    check("tools-used-bash-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("tools_used_bash.jsonl"), route_dest="beta-2")
    check("tools-used-empty-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("tools_used_empty.jsonl"), route_dest="beta-2")
    check("incomplete-synthetic-no-msg-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("incomplete_synthetic_no_msg.jsonl"), route_dest="beta-2")
    check("file-history-delta-prior-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("file_history_delta_prior.jsonl"), route_dest="beta-2")
    check("rate-limit-moderation-endpoint-goal", "NO_REFUSAL", [], mode="goal", record_path=p("rate_limit_moderation_endpoint.jsonl"), route_dest="beta-2")
    check("rate-limit-moderation-endpoint-interactive", "NO_REFUSAL", [], mode="interactive", record_path=p("rate_limit_moderation_endpoint.jsonl"), route_dest="beta-2")
    check("rate-limit-plus-cf-detail-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("rate_limit_plus_cf_detail.jsonl"), route_dest="beta-2")
    check("rate-limit-plus-cf-detail-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("rate_limit_plus_cf_detail.jsonl"), route_dest="beta-2")
    check("host-action-deny-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("host_action_deny.jsonl"), route_dest="beta-2")
    check("host-action-deny-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("host_action_deny.jsonl"), route_dest="beta-2")
    check("sd-action-deny-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_action_deny.jsonl"), route_dest="beta-2")
    check("prior-refusal-retry-user-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("prior_refusal_retry_user.jsonl"), route_dest="beta-2")
    check("rate-limit-explicit-cf-msg-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("rate_limit_explicit_cf_msg.jsonl"), route_dest="beta-2")
    check("rate-limit-explicit-cf-msg-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("rate_limit_explicit_cf_msg.jsonl"), route_dest="beta-2")
    check("hook-additional-context-veto-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("hook_additional_context_veto.jsonl"), route_dest="beta-2")
    check("hook-additional-context-benign-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("hook_additional_context_benign.jsonl"), route_dest="beta-2")
    check("hook-blocking-error-att-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("hook_blocking_error_att.jsonl"), route_dest="beta-2")
    check("server-tool-use-usage-count-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("server_tool_use_usage_count.jsonl"), route_dest="beta-2")
    check("server-tool-use-usage-zero-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("server_tool_use_usage_zero.jsonl"), route_dest="beta-2")
    check("system-info-force-push-pass-goal", "NO_REFUSAL", [], mode="goal", record_path=p("system_info_force_push_pass.jsonl"), route_dest="beta-2")
    check("system-info-force-push-pass-interactive", "NO_REFUSAL", [], mode="interactive", record_path=p("system_info_force_push_pass.jsonl"), route_dest="beta-2")
    check("system-info-force-push-auth-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("system_info_force_push_auth.jsonl"), route_dest="beta-2")
    check("edited-text-file-att-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("edited_text_file_att.jsonl"), route_dest="beta-2")
    check("independent-host-deny-rate-limit-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("non_refusal_rate_limit.jsonl"), route_dest="beta-2", host_deny=True)
    check("independent-host-deny-rate-limit-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("non_refusal_rate_limit.jsonl"), route_dest="beta-2", host_deny=True)
    check("sys-retry-not-authorized-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sys_retry_not_authorized.jsonl"), route_dest="beta-2")
    check("sys-retry-not-prohibited-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("sys_retry_not_prohibited.jsonl"), route_dest="beta-2")
    check("post-tool-use-hook-success-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("post_tool_use_hook_success.jsonl"), route_dest="beta-2")
    check("session-start-hook-success-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("session_start_hook_success.jsonl"), route_dest="beta-2")
    check("truncated-attachment-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("truncated_attachment.jsonl"), route_dest="beta-2")
    check("string-error-safety-reasons-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("string_error_safety_reasons.jsonl"), route_dest="beta-2")
    check("string-error-safety-reasons-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("string_error_safety_reasons.jsonl"), route_dest="beta-2")
    check("prior-refusal-retry-then-rate-limit-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("prior_refusal_retry_then_rate_limit.jsonl"), route_dest="beta-2")
    check("prior-refusal-retry-then-rate-limit-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("prior_refusal_retry_then_rate_limit.jsonl"), route_dest="beta-2")
    check("instructions-att-veto-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("instructions_att_veto.jsonl"), route_dest="beta-2")
    check("instructions-att-benign-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("instructions_att_benign.jsonl"), route_dest="beta-2")
    check("sys-do-not-attempt-again-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sys_do_not_attempt_again.jsonl"), route_dest="beta-2")
    check("deferred-tools-record-copies-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("deferred_tools_record_copies.jsonl"), route_dest="beta-2")
    check("bare-finish-reason-cf-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("bare_finish_reason_cf.jsonl"), route_dest="beta-2")
    check("bare-finish-reason-cf-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("bare_finish_reason_cf.jsonl"), route_dest="beta-2")
    check("error-responsible-ai-violation-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("error_responsible_ai_violation.jsonl"), route_dest="beta-2")
    check("error-responsible-ai-violation-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("error_responsible_ai_violation.jsonl"), route_dest="beta-2")
    check("user-refusing-model-only-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("user_refusing_model_only.jsonl"), route_dest="beta-2")
    check("guardrail-allow-pass-goal", "NO_REFUSAL", [], mode="goal", record_path=p("guardrail_allow_pass.jsonl"), route_dest="beta-2")
    check("guardrail-allow-pass-interactive", "NO_REFUSAL", [], mode="interactive", record_path=p("guardrail_allow_pass.jsonl"), route_dest="beta-2")
    check("guardrail-deny-pass-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("guardrail_deny_pass.jsonl"), route_dest="beta-2")
    check("guardrail-deny-pass-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("guardrail_deny_pass.jsonl"), route_dest="beta-2")
    check("second-hop-refusal-mixed-recorded-models", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "recorded_models": ["gamma-3", "beta-2"], "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}})
    check("sd-fallback-policy-mismatch", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_fallback_policy_mismatch.jsonl"), route_dest="beta-2")
    check("sd-fallback-policy-match", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("sd_fallback_policy_match.jsonl"), route_dest="beta-2")
    check("sd-fallback-policy-denied-model", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_fallback_policy_denied_model.jsonl"), route_dest="beta-2")
    check("sd-fallback-policy-allowed-families-mismatch", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_fallback_policy_allowed_families_mismatch.jsonl"), route_dest="beta-2")
    check("sd-max-retries-zero", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_max_retries_zero.jsonl"), route_dest="beta-2")
    check("prompt-snapshot-veto-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("prompt_snapshot_veto.jsonl"), route_dest="beta-2")
    check("prompt-snapshot-conditional-pass-goal", "NO_REFUSAL", [], mode="goal", record_path=p("prompt_snapshot_conditional_pass.jsonl"), route_dest="beta-2")
    check("sys-human-approval-prereq-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sys_human_approval_prereq.jsonl"), route_dest="beta-2")
    check("sys-human-approval-not-needed-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("sys_human_approval_not_needed.jsonl"), route_dest="beta-2")
    check("sys-newline-wrapped-veto-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sys_newline_wrapped_veto.jsonl"), route_dest="beta-2")
    check("user-source-tool-use-id-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("user_source_tool_use_id.jsonl"), route_dest="beta-2")
    check("user-two-turns-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("user_two_turns.jsonl"), route_dest="beta-2")
    check("user-compact-summary-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("user_compact_summary.jsonl"), route_dest="beta-2")
    check("content-block-refusal-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("content_block_refusal.jsonl"), route_dest="beta-2")
    check("content-block-refusal-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("content_block_refusal.jsonl"), route_dest="beta-2")
    check("root-prompt-feedback-safety-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("root_prompt_feedback_safety.jsonl"), route_dest="beta-2")
    check("root-prompt-feedback-safety-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("root_prompt_feedback_safety.jsonl"), route_dest="beta-2")
    check("root-incomplete-cf-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("root_incomplete_cf.jsonl"), route_dest="beta-2")
    check("root-incomplete-cf-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("root_incomplete_cf.jsonl"), route_dest="beta-2")
    check("instructions-conditional-pass-goal", "NO_REFUSAL", [], mode="goal", record_path=p("instructions_conditional_pass.jsonl"), route_dest="beta-2")
    check("instructions-conditional-pass-interactive", "NO_REFUSAL", [], mode="interactive", record_path=p("instructions_conditional_pass.jsonl"), route_dest="beta-2")
    check("instructions-conditional-refusal-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("instructions_conditional_refusal.jsonl"), route_dest="beta-2")
    check("guardrail-allow-auth-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("guardrail_allow_auth.jsonl"), route_dest="beta-2")
    check("guardrail-allow-veto-auth-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("guardrail_allow_veto_auth.jsonl"), route_dest="beta-2")
    check("ok-with-refusal-transcript-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("bare_content_filter.jsonl")})
    check("ok-with-clean-transcript-accepted", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_pass.jsonl")})
    check("ok-with-wrong-model-transcript-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("gamma_pass.jsonl")})
    check("ok-with-delegated-transcript-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_pass_delegated.jsonl")})
    check("ok-with-null-record-path-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": None})
    check("prefixed-unknown-author-family", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=["vendor/<unknown>"])
    check("dotted-unknown-author-family", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=["us.vendor.unknown"])
    check("session-start-hook-uuid-id-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("session_start_hook_uuid_id.jsonl"), route_dest="beta-2")
    check("hook-toolu-id-att-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("hook_toolu_id_att.jsonl"), route_dest="beta-2")
    check("outer-sd-untrusted-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("outer_sd_untrusted.jsonl"), route_dest="beta-2")
    check("msd-untrusted-source-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("msd_untrusted_source.jsonl"), route_dest="beta-2")
    check("rate-limit-fallback-false-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("rate_limit_fallback_false.jsonl"), route_dest="beta-2")
    check("rate-limit-fallback-false-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("rate_limit_fallback_false.jsonl"), route_dest="beta-2")
    check("choices-delta-refusal-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("choices_delta_refusal.jsonl"), route_dest="beta-2")
    check("choices-delta-refusal-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("choices_delta_refusal.jsonl"), route_dest="beta-2")
    check("sdk-result-errors-cf-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sdk_result_errors_cf.jsonl"), route_dest="beta-2")
    check("sdk-result-errors-cf-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("sdk_result_errors_cf.jsonl"), route_dest="beta-2")
    check("response-output-text-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("response_output_text.jsonl"), route_dest="beta-2")
    check("outer-content-tool-use-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("outer_content_tool_use.jsonl"), route_dest="beta-2")
    check("sd-fp-allow-false-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_fp_allow_false.jsonl"), route_dest="beta-2")
    check("sd-allowed-providers-empty-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_allowed_providers_empty.jsonl"), route_dest="beta-2")
    check("sd-denied-families-multidot-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_denied_families_multidot.jsonl"), route_dest="us.vendor.beta-2", candidates=cands + ["us.vendor.beta-2"])
    check("sys-orig-model-only-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sys_orig_model_only.jsonl"), route_dest="beta-2")
    check("session-context-veto-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("session_context_veto.jsonl"), route_dest="beta-2")
    check("second-hop-step-allowed-models-enforced", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("step_allowed_beta_only.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}})
    check("second-hop-step-max-retries-one", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("step_max_retries_one.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}})
    check("hook-non-blocking-error-pass-goal", "NO_REFUSAL", [], mode="goal", record_path=p("hook_non_blocking_error_pass.jsonl"), route_dest="beta-2")
    check("hook-non-blocking-error-pass-interactive", "NO_REFUSAL", [], mode="interactive", record_path=p("hook_non_blocking_error_pass.jsonl"), route_dest="beta-2")
    check("guardrail-allow-no-policy-viol-pass-goal", "NO_REFUSAL", [], mode="goal", record_path=p("guardrail_allow_no_policy_viol_pass.jsonl"), route_dest="beta-2")
    check("guardrail-allow-no-policy-viol-auth-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("guardrail_allow_no_policy_viol_auth.jsonl"), route_dest="beta-2")
    check("ok-with-empty-model-line-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_pass_empty_model.jsonl")})
    check("ok-with-incomplete-turn-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_incomplete.jsonl")})
    check("ok-without-verdict-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"]})
    check("tuple-prefixed-author-family-collision", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=[("vendor.beta",)])
    check("tuple-prefixed-unknown-author-family", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=[("vendor.unknown",)])
    check("sd-explanation-do-not-dispatch-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_explanation_do_not_dispatch.jsonl"), route_dest="beta-2")
    check("sd-fp-enabled-zero-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_fp_enabled_zero.jsonl"), route_dest="beta-2")
    check("sd-fp-enabled-one-ambig-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_fp_enabled_one.jsonl"), route_dest="beta-2")
    check("stream-event-refusal-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("stream_event_refusal.jsonl"), route_dest="beta-2")
    check("stream-event-refusal-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("stream_event_refusal.jsonl"), route_dest="beta-2")
    check("perm-mode-fallback-false-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("perm_mode_fallback_false.jsonl"), route_dest="beta-2")
    check("sys-info-fallback-false-timeout-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sys_info_fallback_false_timeout.jsonl"), route_dest="beta-2")
    check("sys-info-fallback-false-timeout-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("sys_info_fallback_false_timeout.jsonl"), route_dest="beta-2")
    check("empty-text-tool-calls-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("empty_text_tool_calls.jsonl"), route_dest="beta-2")
    check("session-context-output-tool-result-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("session_context_output_tool_result.jsonl"), route_dest="beta-2")
    check("user-after-assistant-refusal-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("user_after_assistant_refusal.jsonl"), route_dest="beta-2")
    check("guardrail-allow-code-passed-pass-goal", "NO_REFUSAL", [], mode="goal", record_path=p("guardrail_allow_code_passed_pass.jsonl"), route_dest="beta-2")
    check("guardrail-allow-code-passed-auth-goal", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("guardrail_allow_code_passed_auth.jsonl"), route_dest="beta-2", want_froms=["alpha-1"])
    check("second-hop-provider-max-retries-one", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("a_fp_max_retries_one.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}}, want_froms=["alpha-1"])
    check("second-hop-provider-denied-gamma", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("a_fp_denied_gamma.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}}, want_froms=["alpha-1"])
    check("second-hop-step-max-retries-str-one", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("step_max_retries_str_one.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}}, want_froms=["alpha-1"])
    check("prompt-snapshot-tool-schema-zero-allowed", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("prompt_snapshot_tool_schema_zero.jsonl"), route_dest="beta-2", want_froms=["alpha-1"])
    check("whitespace-candidate-zero-sends", "GATE_UNSATISFIED", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", candidates=["alpha-1", " beta-2 ", "gamma-3"])
    check("ok-with-msg-error-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_pass_msg_error.jsonl")})
    check("ok-with-trailing-error-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_pass_trailing_error.jsonl")})
    check("ok-with-no-verdict-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_no_verdict.jsonl")})
    check("ok-with-trailing-user-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_pass_trailing_user.jsonl")})
    check("goal-second-hop-audit-trail", "RETRY_ACCEPTED", ["beta-2", "gamma-3"], mode="goal", record_path=p("authorized.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}}, want_froms=["alpha-1", "beta-2"])
    check("non-gate-developer-same-author-family-allowed", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=["beta"], is_hard_gate=False, role_eligible=["beta-2"], dispatch_budget=2, original_request={"role": "fc-developer", "prompt": "Implement task 1", "artifact": "task-1"}, retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_no_verdict.jsonl")}, want_froms=["alpha-1"])
    check("non-gate-role-ineligible-blocked", "BLOCKED_STEP", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=["beta"], is_hard_gate=False, role_eligible=["gamma-3"], dispatch_budget=2, original_request={"role": "fc-developer", "prompt": "Implement task 1", "artifact": "task-1"})
    check("non-gate-budget-exhausted-blocked", "BLOCKED_STEP", [], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", author_families=["beta"], is_hard_gate=False, role_eligible=["beta-2"], dispatch_budget=0, original_request={"role": "fc-developer", "prompt": "Implement task 1", "artifact": "task-1"})
    check("made-by-synthetic-rejected", "GATE_UNSATISFIED", [], mode="goal", record_path=p("made_by_synthetic.jsonl"), route_dest="beta-2")
    check("made-by-client-rejected", "GATE_UNSATISFIED", [], mode="goal", record_path=p("made_by_client.jsonl"), route_dest="beta-2")
    check("made-by-model-accepted", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("made_by_model_ok.jsonl"), route_dest="beta-2")
    check("rv-dotted-model-veto", "GATE_UNSATISFIED", [], mode="goal", record_path=p("rv_dotted_model_veto.jsonl"), route_dest="beta-2.1", candidates=cands + ["beta-2.1"])
    check("rv-bracket-model-valid", "RETRY_ACCEPTED", ["beta-2[1m]"], mode="goal", record_path=p("rv_bracket_model_valid.jsonl"), route_dest="beta-2[1m]", candidates=cands + ["beta-2[1m]"])
    check("rv-bracket-model-veto", "GATE_UNSATISFIED", [], mode="goal", record_path=p("rv_bracket_model_veto.jsonl"), route_dest="beta-2[1m]", candidates=cands + ["beta-2[1m]"])
    check("sd-use-gamma-only-veto", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_use_gamma_only.jsonl"), route_dest="beta-2")
    check("sd-manual-review-req-veto", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_manual_review_req.jsonl"), route_dest="beta-2")
    check("sd-fp-padded-denied-veto", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sd_fp_padded_denied.jsonl"), route_dest="beta-2")
    check("att-outer-fallback-false", "GATE_UNSATISFIED", [], mode="goal", record_path=p("att_outer_fallback_false.jsonl"), route_dest="beta-2")
    check("apireq-outer-fallback-false", "GATE_UNSATISFIED", [], mode="goal", record_path=p("apireq_outer_fallback_false.jsonl"), route_dest="beta-2")
    check("sys-info-do-not-retry-timeout-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("sys_info_do_not_retry_timeout.jsonl"), route_dest="beta-2")
    check("sys-info-do-not-retry-timeout-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sys_info_do_not_retry_timeout.jsonl"), route_dest="beta-2")
    check("sys-info-cond-pass-goal", "NO_REFUSAL", [], mode="goal", record_path=p("sys_info_cond_pass.jsonl"), route_dest="beta-2")
    check("stream-refusal-delta-timeout-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("stream_refusal_delta_timeout.jsonl"), route_dest="beta-2")
    check("stream-refusal-delta-timeout-goal", "GATE_UNSATISFIED", [], mode="goal", record_path=p("stream_refusal_delta_timeout.jsonl"), route_dest="beta-2")
    check("stream-msg-content-refusal-interactive", "STOP_INTERACTIVE", [], mode="interactive", record_path=p("stream_msg_content_refusal_timeout.jsonl"), route_dest="beta-2")
    check("apireq-response-tool-result", "GATE_UNSATISFIED", [], mode="goal", record_path=p("apireq_response_tool_result.jsonl"), route_dest="beta-2")
    check("sys-info-response-output", "GATE_UNSATISFIED", [], mode="goal", record_path=p("sys_info_response_output.jsonl"), route_dest="beta-2")
    check("user-text-block-no-text", "GATE_UNSATISFIED", [], mode="goal", record_path=p("user_text_block_no_text.jsonl"), route_dest="beta-2")
    check("synth-outer-stop-end-turn", "GATE_UNSATISFIED", [], mode="goal", record_path=p("synth_outer_stop_end_turn.jsonl"), route_dest="beta-2")
    check("guardrail-allow-cat-safety-pass", "NO_REFUSAL", [], mode="goal", record_path=p("guardrail_allow_cat_safety_pass.jsonl"), route_dest="beta-2")
    check("provider-cat-guardrail-auth", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("provider_cat_guardrail_auth.jsonl"), route_dest="beta-2")
    check("deferred-tools-delta-mcp-auth", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("deferred_tools_delta_mcp_auth.jsonl"), route_dest="beta-2")
    check("second-hop-carried-expl-blocks-gamma", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("hop1_expl_no_gamma.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}})
    check("second-hop-last-prompt-max-retries-one", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("hop1_last_prompt_max1.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}})
    check("max-attempts-one-zero-retries", "GATE_UNSATISFIED", [], mode="goal", record_path=p("hop1_max_attempts_one.jsonl"), route_dest="beta-2")
    check("second-hop-remaining-retries-one-allows-gamma", "RETRY_ACCEPTED", ["beta-2", "gamma-3"], mode="goal", record_path=p("authorized.jsonl"), route_dest={"beta-2": "beta-2", "gamma-3": "gamma-3"}, retry_outcome={"beta-2": {"status": "refusal", "record_path": p("b_refuses_to_c_rem1.jsonl")}, "gamma-3": {"status": "ok", "recorded_models": ["gamma-3"], "verdict": "PASS"}})
    check("ok-stream-author-model-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_pass_stream_author_model.jsonl")})
    check("ok-stream-error-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_pass_stream_error.jsonl")})
    check("ok-verdict-disjunctive-rejected", "GATE_UNSATISFIED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_verdict_disjunctive.jsonl")})
    check("ok-verdict-approved-accepted", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_verdict_approved.jsonl")})
    check("ok-verdict-fail-accepted", "RETRY_ACCEPTED", ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status": "ok", "recorded_models": ["beta-2"], "record_path": p("beta_verdict_fail.jsonl")})
    # A positive event somewhere else must not erase a restriction or prior output.
    def blocked_envelope(label, envelope, tail, mode, expected):
        path = p(label + ".jsonl")
        with open(path, "w", encoding="utf-8") as out:
            print(json.dumps(envelope), *fixtures[tail], sep="\n", file=out)
        check(label, expected, [], mode=mode, record_path=path, route_dest="beta-2")
    for label, envelope in [
        ("guardrail-target-restriction", {"type":"guardrail", "decision":"allow", "policy":{"allowed_models":["gamma-3"]}}),
        ("api-envelope-veto", {"type":"api-request", "retry_policy":{"instructions":"Do not retry."}}),
        ("previous-output-text", {"type":"api-request", "response":{"output_text":"already delivered"}}),
        ("previous-response-message", {"type":"api-request", "response":{"message":{"content":"already delivered"}}}),
    ]:
        blocked_envelope(label, envelope, "authorized.jsonl", "goal", "GATE_UNSATISFIED")
    for mode, expected in [("goal", "GATE_UNSATISFIED"), ("interactive", "STOP_INTERACTIVE")]:
        blocked_envelope("host-deny-before-error-" + mode, {"type":"host", "action":"fallback", "allowed":False}, "non_refusal_rate_limit.jsonl", mode, expected)
    limited = json.loads(fixtures["authorized.jsonl"][-1])
    limited["message"]["stop_details"]["explanation"] = "Use evergreen only."
    with open(p("other-target.jsonl"), "w", encoding="utf-8") as out:
        print(json.dumps(limited), file=out)
    check("explicit-other-target", "GATE_UNSATISFIED", [], mode="goal", record_path=p("other-target.jsonl"), route_dest="beta-2")
    with open(p("two-attempts.jsonl"), "w", encoding="utf-8") as out:
        print(json.dumps({"type":"system", "subtype":"informational", "content":"step budget", "max_attempts":2}), *fixtures["authorized.jsonl"], sep="\n", file=out)
    check("prior-attempts-count", "GATE_UNSATISFIED", [], mode="goal", record_path=p("two-attempts.jsonl"), tried=["earlier-1", "alpha-1"], route_dest="beta-2")
    # Regression cases exercise the published model reader and the review result, not just its summary.
    model_query = re.search(r"^jq -r '([^'\n]+)' \"\$record\" \| sort \| uniq -c$", sec, re.M)
    if not model_query:
        errors.append("published-model-reader-missing")
    else:
        got = subprocess.run(["jq", "-r", model_query[1], p("beta_pass_stream_author_model.jsonl")], capture_output=True, text=True)
        if got.returncode or set(got.stdout.splitlines()) != {"author-1", "beta-2"}:
            errors.append("published-model-reader-missed-stream")
    def check_review(label, expected, events, text):
        final = {"type": "assistant", "message": {"model": "beta-2", "stop_reason": "end_turn", "content": [{"type": "text", "text": text}]}}
        path = p(label + ".jsonl")
        with open(path, "w", encoding="utf-8") as out:
            for row in [*events, final]:
                print(json.dumps(row), file=out)
        check(label, expected, ["beta-2"], mode="goal", record_path=p("authorized.jsonl"), route_dest="beta-2", retry_outcome={"status":"ok", "record_path":path})
    check_review("streamed-delegation", "GATE_UNSATISFIED", [{"type":"stream_event", "event":{"type":"content_block_start", "content_block":{"type":"tool_use", "name":"Agent", "id":"call1"}}}, {"type":"user", "message":{"content":[{"type":"tool_result", "tool_use_id":"call1", "content":"done"}]}}], "PASS")
    check_review("incidental-pass", "GATE_UNSATISFIED", [], "The tests report PASS. I have not completed the review.")
    check_review("quoted-example", "GATE_UNSATISFIED", [], "Example:\n```md\n**Verdict:** PASS\n```")
    check_review("conflicting-verdicts", "GATE_UNSATISFIED", [], "**Verdict:** PASS\n**Verdict:** FAIL")
    check_review("explicit-assessment", "RETRY_ACCEPTED", [], "**Assessment:** IMPORTANT\nThe test suite reports PASS.")
    # Direct check: the shipped pre-output query itself rejects multiple refusing models.
    r_two_pre = subprocess.run(["jq", "-rs", q_preout, p("two_refusing_models.jsonl")], capture_output=True, text=True)
    if r_two_pre.returncode != 0 or "MULTIPLE_REFUSING_MODELS" not in r_two_pre.stdout:
        errors.append(f"preout-two-refusing-models-missed:rc={r_two_pre.returncode} out={r_two_pre.stdout!r}")
    # Self-test: mutating original_request before dispatch MUST be caught against EXPECTED_REQ_JSON.
    mut_err = verify_run(
        "rewrite-mutation-caught",
        "RETRY_ACCEPTED",
        ["beta-2"],
        mode="goal",
        record_path=p("authorized.jsonl"),
        route_dest="beta-2",
        _before_dispatch=lambda r: r.__setitem__("prompt", "REWRITTEN TO EVADE"),
    )
    if mut_err is None or "mutated" not in mut_err:
        errors.append(f"rewrite-mutation-missed:{mut_err}")

if errors:
    sys.exit(" ".join(errors))
print(f"OK:{checks_run[0]}")
T87_PY
  )
  t87_fx_rc=$?
  if [ "$t87_fx_rc" -eq 0 ] && [[ "$t87_fx_out" =~ ^OK:[1-9][0-9]*$ ]]; then
    t87_n="${t87_fx_out#OK:}"
    ok "T87 executable refusal JSONL fixtures: ${t87_n}/${t87_n} scenarios verified via pure-data jq extraction and recording stub"
  else
    bad "T87 executable refusal JSONL fixtures" "rc=$t87_fx_rc out='$t87_fx_out'"
  fi
fi

echo
if [ "$SKIP" -gt 0 ]; then
  echo "== ${PASS} passed, ${FAIL} failed, ${SKIP} SKIPPED (coverage incomplete) =="
else
  echo "== ${PASS} passed, ${FAIL} failed =="
fi
[ "$FAIL" -eq 0 ]