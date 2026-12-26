#!/usr/bin/env bash
# Prove that the real Claude Code and Copilot CLIs both install the plugin from
# this checkout, and that both accept the repository settings file. Every home
# is a temp directory and no credential is passed on, so nothing personal is
# read or changed. No model runs, so this cannot prove a skill triggers.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
want="$(find "$root/skills" -mindepth 2 -maxdepth 2 -name SKILL.md | wc -l | tr -d ' ')"
fail=0

isolated() { # home, command...
  local home="$1"; shift
  mkdir -p "$home"
  env -u GH_TOKEN -u GITHUB_TOKEN -u COPILOT_GITHUB_TOKEN -u ANTHROPIC_API_KEY \
      -u COPILOT_HOME -u CLAUDE_CONFIG_DIR -u XDG_CONFIG_HOME HOME="$home" "$@"
}
step() { # label, command...
  local label="$1"; shift
  if "$@" >"$tmp/log" 2>&1; then echo "ok    $label"
  else echo "FAIL  $label"; tail -5 "$tmp/log" | sed 's/^/      /'; fail=1; fi
}
usable() { # home, dir, cli: enabled, with every skill where the CLI loads it from
  (cd "$2" && isolated "$1" "$3" plugin list --json) | python3 -c '
import glob, json, os, sys
home, want = sys.argv[1], int(sys.argv[2])
found = json.load(sys.stdin)
mine = [p for p in found if p.get("id") == "feature-crew@feature-crew" or (p.get("name"), p.get("marketplace")) == ("feature-crew", "feature-crew")]
if not mine or not all(p.get("enabled") for p in mine):
    sys.exit(f"feature-crew is not enabled: {found}")
for p in mine:
    # Claude Code reports installPath; Copilot reports rootPath only when it
    # loads a local checkout in place, else it installs into its own home.
    where = p.get("installPath") or p.get("rootPath") or os.path.join(home, ".copilot/installed-plugins/feature-crew/feature-crew")
    n = len(glob.glob(os.path.join(glob.escape(where), "skills/fc-*/SKILL.md")))
    if n != want:
        sys.exit(f"{where} holds {n} of {want} skills")
    print(where)' "$1" "$want" > "$tmp/where"
}
scripts_run() { # the skills call these by path, so they must start from the installed copy
  local where out want_line
  [ -s "$tmp/where" ] || { echo "no enabled install to run them from"; return 1; }
  while IFS= read -r where; do
    out="$(cd / && { bash "$where/scripts/ci-watch.sh"; bash "$where/scripts/cost-report.sh" --line "$tmp/none"
      bash "$where/scripts/verify-review.sh" "$tmp/none" --author-family x; } 2>&1 || true)"
    for want_line in 'usage: ci-watch.sh' 'Cost: ' 'GATE UNSATISFIED'; do
      printf '%s\n' "$out" | grep "^$want_line" || { printf '%s\n%s\n' "no '$want_line' from $where" "$out"; return 1; }
    done
  done < "$tmp/where"
}

for cli in claude copilot; do
  if ! command -v "$cli" >/dev/null 2>&1; then echo "FAIL  $cli is not installed"; fail=1; continue; fi
  echo "== $cli $(isolated "$tmp/version" "$cli" --version 2>/dev/null | head -1)"
  home="$tmp/$cli-user"
  step "$cli: add this checkout as a marketplace" isolated "$home" "$cli" plugin marketplace add "$root"
  step "$cli: install the plugin" isolated "$home" "$cli" plugin install feature-crew@feature-crew
  step "$cli: enabled with all $want skills" usable "$home" "$tmp" "$cli"
  step "$cli: the skills' scripts run from the install" scripts_run

  # A repository that carries only the settings file, set up as the wiki says.
  repo="$tmp/$cli-repo"; home="$tmp/$cli-project"
  mkdir -p "$repo/.claude"
  cp "$root/.claude/settings.json" "$repo/.claude/"
  git init -q "$repo"
  if [ "$cli" = claude ]; then
    step "claude: repository settings, add the marketplace" \
      isolated "$home" bash -c 'cd "$1" && claude plugin marketplace add D0n9X1n/feature-crew --scope project' _ "$repo"
    step "claude: repository settings, install" \
      isolated "$home" bash -c 'cd "$1" && claude plugin install feature-crew@feature-crew --scope project' _ "$repo"
    step "claude: the committed settings file needs no edit" python3 -c '
import json, sys
a, b = (json.load(open(p)) for p in sys.argv[1:])
sys.exit(0 if a == b else f"the CLI rewrote it: {b}")' "$root/.claude/settings.json" "$repo/.claude/settings.json"
  else
    step "copilot: repository settings supply the marketplace" \
      isolated "$home" bash -c 'cd "$1" && copilot plugin marketplace list | grep feature-crew' _ "$repo"
    step "copilot: repository settings, install" \
      isolated "$home" bash -c 'cd "$1" && copilot plugin install feature-crew@feature-crew' _ "$repo"
  fi
  step "$cli: repository settings, enabled with all $want skills" usable "$home" "$repo" "$cli"
done
exit "$fail"
