#!/usr/bin/env bash
# Watch GitHub Actions on one exact commit until the result is certain.
#
# Usage:
#   ci-watch.sh --pr <number> --head <sha> --expect <workflow file>... [options]
#   ci-watch.sh --ref <branch or tag> --head <sha> --expect <workflow file>... [options]
#   ci-watch.sh --preflight [-R owner/repo]
#
#   --expect FILE[:EVENT]
#                   a workflow in .github/workflows that must run, by its trigger
#                   (default pull_request with --pr, push with --ref); repeat
#                   it, or use `none` when no workflow should run
#   --grace SEC     how long a missing workflow or required check may take to appear (default 300)
#   --retry-hours H how long lost runners are retried, from the run's creation (default 8)
#   --interval SEC  poll interval (default 30)
#   -R OWNER/REPO   another repository
#
# The first line is `outcome: <word>`; exit 0 only for `passed`:
#   passed           every expected workflow ran a job that succeeded, and
#                    nothing that counts failed
#   failed, cancelled, skipped
#                    a check that counts, or a whole expected workflow, was
#   not-started      an expected workflow or required check never appeared
#   no-ci            the commit has no workflow files; none-expected: it has, and none ran
#   retry-limit      a job still has no runner after the retry time
#   action-required  a run waits for a person
#   head-changed, pr-merged, pr-closed, api-error, timed-out
#
# With --pr, the base branch's required checks decide; without any, every check
# does. With --ref, only the expected workflows of that branch or tag count. A
# manual or scheduled run, or another PR's, never stands in for an expected one.
# Only jobs that no runner picked up are rerun, and only when nothing else in
# the run failed or was cancelled. Needs gh; works in Bash 3.2.
set -uo pipefail
S=$'\037'
PR="" REF="" HEAD_SHA="" EXPECT="" PREFLIGHT=0 GRACE=300 RETRY_HOURS=8 INTERVAL=30
usage() { echo "ci-watch: $1" >&2; echo "usage: ci-watch.sh (--pr N | --ref NAME) --head SHA --expect FILE|none... [--grace SEC] [--retry-hours H] [--interval SEC] [-R OWNER/REPO] | --preflight" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --preflight) PREFLIGHT=1; shift; continue ;;
    --pr|--ref|--head|--expect|--grace|--retry-hours|--interval|-R) [ $# -ge 2 ] && [ -n "$2" ] || usage "missing value for $1" ;;
    *) usage "unknown option $1" ;;
  esac
  case "$1" in
    --pr) PR=$2 ;; --ref) REF=$2 ;; --head) HEAD_SHA=$2 ;; -R) export GH_REPO="$2" ;;
    --expect) EXPECT="$EXPECT${2##*/}"$'\n' ;;
    --grace) GRACE=$2 ;; --retry-hours) RETRY_HOURS=$2 ;; --interval) INTERVAL=$2 ;;
  esac
  shift 2
done
case "$GRACE$RETRY_HOURS$INTERVAL" in *[!0-9]*) usage "--grace, --retry-hours and --interval take whole numbers" ;; esac
[ "$INTERVAL" -gt 0 ] || usage "--interval must be at least 1"

ERR=$(mktemp) || exit 2
trap 'rm -f "$ERR"' EXIT
API="repos/{owner}/{repo}"
api() { gh api --paginate "$API/$1" --jq "$2" 2>"$ERR"; }

# The longest regular wait, in minutes, that one cron line allows.
# shortcut: ranges and day lists count as an hour, a day, a week or a month, parse whole expressions if a finer warning matters
longest_gap() { # comma-separated numbers, cycle length
  local n first="" last="" gap=0
  for n in $(tr ',' '\n' <<< "$1" | sort -n); do
    n=$((10#$n)); first=${first:-$n}
    [ -z "$last" ] || [ $((n - last)) -le "$gap" ] || gap=$((n - last))
    last=$n
  done
  [ $((first + $2 - last)) -le "$gap" ] || gap=$((first + $2 - last))
  echo "$gap"
}
cron_minutes() { # minute, hour, day of month, day of week
  if [ "$4" != '*' ]; then echo 10080
  elif [ "$3" != '*' ]; then echo 44640
  else case "$2" in
    '*') case "$1" in '*') echo 1 ;; '*/'*[!0-9]*|*[!0-9,*/]*) echo 60 ;; '*/'*) echo "${1#*/}" ;; *) longest_gap "$1" 60 ;; esac ;;
    '*/'*[!0-9]*|*[!0-9,*/]*) echo 1440 ;;
    '*/'*) echo $((${2#*/} * 60)) ;;
    *) echo $(($(longest_gap "$2" 24) * 60)) ;;
  esac; fi
}

# Print each workflow with its last run, and warn where CI looks paused. The API
# can call a paused workflow active, so a schedule that stopped is the sign.
preflight() {
  local list id path state created last source crons minute hour dom dow period shortest now file
  now=$(date +%s)
  list=$(api 'actions/workflows?per_page=100' '.workflows[]|select(.path|startswith(".github/"))|[(.id|tostring),.path,.state,(.created_at|sub("\\.[0-9]+";"")|if endswith("Z") then fromdateiso8601 else (.[0:19]+"Z"|fromdateiso8601) end|tostring)]|join("\u001f")') || return 1
  while IFS=$S read -r id path state created; do
    [ -n "$id" ] || continue
    last=$(gh api "$API/actions/workflows/$id/runs?per_page=1" --jq '.workflow_runs[0].created_at // "never"' 2>"$ERR") || return 1
    printf 'workflow: %s | %s | %s\n' "$path" "$state" "$last"
    if [ "$state" != active ]; then echo "warn: $path is $state; ask the user to check the Actions tab"; continue; fi
    source=$(gh api -H 'Accept: application/vnd.github.raw' "$API/contents/$path" 2>"$ERR") \
      || { echo "warn: $path could not be read, so its schedule is unchecked: $(head -1 "$ERR")"; continue; }
    crons=$(sed -n "s/^[^#]*cron:[[:space:]]*[\"']\{0,1\}\([^\"'#]*\).*/\1/p" <<< "$source")
    [ -n "$crons" ] || continue
    shortest=44640
    while read -r minute hour dom _ dow; do
      period=$(cron_minutes "$minute" "$hour" "$dom" "$dow")
      [ "$period" -ge "$shortest" ] || shortest=$period
    done <<< "$crons"
    last=$(gh api "$API/actions/workflows/$id/runs?event=schedule&per_page=1" --jq '.workflow_runs[0].created_at // empty|fromdateiso8601' 2>"$ERR") || return 1
    [ $((now - ${last:-$created})) -le $(((2 * shortest + 1440) * 60)) ] || echo "warn: $path is scheduled ($(tr '\n' ',' <<< "$crons")) but has not run on time; GitHub may have paused this repository's workflows, so ask the user to check the Actions tab"
  done <<< "$list"
  [ -z "${GH_REPO-}" ] || return 0
  for file in .github/workflows/*.yml .github/workflows/*.yaml; do
    [ -f "$file" ] || continue
    case "$list" in *"$S$file$S"*) ;; *) echo "warn: $file is in this checkout but GitHub does not list it; that is normal only for a new file" ;; esac
  done
}
if [ "$PREFLIGHT" = 1 ]; then preflight || { cat "$ERR" >&2; exit 1; }; exit 0; fi
case "$HEAD_SHA" in *[!0-9a-f]*) HEAD_SHA="" ;; esac
[ "${#HEAD_SHA}" -ge 40 ] || usage "--head needs the full commit id"
[ -n "$EXPECT" ] || usage "--expect is required; use none when no workflow should run"
if [ -n "$PR" ] && [ -n "$REF" ] || [ -z "$PR$REF" ]; then usage "give exactly one of --pr and --ref"; fi
trigger=pull_request; [ -n "$PR" ] || trigger=push
WANT="" # one file:event per line
while IFS= read -r item; do
  case "$item" in
    '') ;;
    none) [ "$EXPECT" = $'none\n' ] || usage "--expect none stands alone" ;;
    *:*[!a-z_]*) WANT="$WANT$item:$trigger"$'\n' ;;
    *:?*) WANT="$WANT$item"$'\n' ;;
    *) WANT="$WANT$item:$trigger"$'\n' ;;
  esac
done <<< "$EXPECT"

START=$(date +%s)
# A rerun near the retry limit may still use GitHub's six-hour job maximum.
DEADLINE=$((START + (RETRY_HOURS + 6) * 3600))
NOTES="" ROWS="" RERUN="" REQUIRED="" ACTIONS_APP=15368
finish() { # outcome, next step
  echo "outcome: $1"
  echo "head: $HEAD_SHA"
  [ -z "$ROWS" ] || printf '%s' "$ROWS"
  [ -z "$NOTES" ] || printf '%s' "$NOTES" | awk '!seen[$0]++'
  [ -z "${2-}" ] || echo "next: $2"
  [ "$1" = passed ]; exit
}
note() { NOTES="${NOTES}note: $1"$'\n'; }
row() { ROWS="${ROWS}check: $1 | $2 | $3"$'\n'; SEEN="$SEEN$1$S${4:-$ACTIONS_APP}"$'\n'; } # name, result, url, app
listed() { grep -Fxq -- "$1" <<< "$2"; } # item, newline-separated list
add() { eval "$1=\"\${$1}\${$1:+, }\$2\""; }

# The checks that branch rules or classic protection require, one `name, app id`
# per line; an empty app accepts any. Only a plan that has no branch rules
# counts as none; any other failure is an API error.
load_required() { # base branch
  local rules classic branch=${1//\//%2F}
  rules=$(api "rules/branches/$branch" '.[]|select(.type=="required_status_checks")|.parameters.required_status_checks[]|[.context,(.integration_id // ""|tostring)]|join("\u001f")') || {
    grep -q 'Upgrade to GitHub' "$ERR" || { echo "cannot read the required checks: $(head -1 "$ERR")" > "$ERR.x"; mv "$ERR.x" "$ERR"; return 1; }
    rules=""; }
  classic=$(api "branches/$branch" '.protection.required_status_checks // {}|(if (.checks // []|length) > 0 then .checks[]|[.context,(.app_id // ""|tostring)] else (.contexts // [])[]|[.,""] end)|join("\u001f")') || return 1
  REQUIRED=$(printf '%s\n%s\n' "$rules" "$classic" | sed -e '/^$/d' -e "s/$S-1\$/$S/" | sort -u)
}
same_app() { [ -z "$1" ] || [ "$1" = "$2" ]; } # required app, seen app
counts() { # check name, app
  local name app
  [ -n "$REQUIRED" ] || return 0
  while IFS=$S read -r name app; do [ "$name" = "$1" ] && same_app "$app" "${2:-$ACTIONS_APP}" && return 0; done <<< "$REQUIRED"
  return 1
}
rule_spelling() { # status name, the same in lower case; prints the required check's own spelling when only case differs
  local name app
  while IFS=$S read -r name app; do
    [ "$(tr '[:upper:]' '[:lower:]' <<< "$name")" != "$2" ] || { printf '%s\n' "$name"; return; }
  done <<< "$REQUIRED"
  printf '%s\n' "$1"
}
seen() { # required name, required app
  local name app
  while IFS=$S read -r name app; do [ "$name" = "$1" ] && same_app "$2" "$app" && return 0; done <<< "$SEEN"
  return 1
}

judge() { # name, status, conclusion, url, app; sorts one finished or pending check
  local result=${3:-$2}
  row "$1" "$result" "$4" "${5-}"
  if ! counts "$1" "${5-}"; then return 0; fi
  if [ "$2" != completed ]; then add PENDING "$1"; return 0; fi
  case "$3" in
    success|neutral) ;;
    skipped) if [ -n "$REQUIRED" ]; then add SKIPPED "$1"; fi ;;
    cancelled) add CANCELLED "$1" ;;
    action_required) add ATTENTION "$1" ;;
    *) add FAILED "$1" ;;
  esac
}

# One look at everything. Returns 1 on an API error, so nothing half-read is judged.
look() {
  local view state now_head base runs found path jobs id attempt event status conclusion created url
  local jid name status2 steps list good text run_lost lost_optional run_other checks w c key keys="" expected prs repo app slug head_branch="" head_repo="" before
  ROWS="" SEEN="" PENDING="" FAILED="" CANCELLED="" SKIPPED="" ATTENTION="" LOST="" MISSING="" ABSENT="" OTHER="" ANY=0 BUSY=0
  if [ -n "$PR" ]; then
    view=$(gh pr view "$PR" --json state,headRefOid,baseRefName,headRefName,headRepository,headRepositoryOwner --jq '[.state,.headRefOid,.baseRefName,.headRefName,((.headRepositoryOwner.login // "")+"/"+(.headRepository.name // ""))]|join("\u001f")' 2>"$ERR") || return 1
    IFS=$S read -r state now_head base head_branch head_repo <<< "$view"
    case "$state" in
      MERGED) finish pr-merged ;;
      CLOSED) finish pr-closed ;;
    esac
    [ "$now_head" = "$HEAD_SHA" ] || finish head-changed "the PR head is now $now_head; verify it, then watch that commit"
    # Read every time: the base or its rules can change during a long watch.
    load_required "$base" || return 1
    checks=$(api "commits/$HEAD_SHA/check-runs?per_page=100" '.check_runs[]|[.name,.status,(.conclusion // ""),(.html_url // ""),(.app.id // ""|tostring),(.app.slug // "")]|join("\u001f")') || return 1
    while IFS=$S read -r name status c w app slug; do
      [ -n "$name" ] || continue
      if [ "$slug" = github-actions ]; then ACTIONS_APP=$app; continue; fi # judged below, by run
      ANY=1; judge "$name" "$status" "$c" "$w" "$app"
    done <<< "$checks"
  fi
  runs=$(api "actions/runs?head_sha=$HEAD_SHA&per_page=100" '.workflow_runs[]|[(.id|tostring),(.path|split("@")[0]|split("/")|last),.event,(.head_branch // ""),.status,(.conclusion // ""),(.run_attempt|tostring),(.created_at|fromdateiso8601|tostring),.html_url,(" "+([.pull_requests[]?.number|tostring]|join(" "))+" "),(.head_repository.full_name // "")]|join("\u001f")') || return 1
  # Newest first, so the first run of a workflow and event is the one that counts.
  runs=$(printf '%s\n' "$runs" | sort -t "$S" -k1,1nr)
  found=""
  while IFS=$S read -r id path event branch status conclusion attempt created url prs repo; do
    [ -n "$id" ] || continue
    key="$path:$event" expected=0
    ! listed "$key" "$WANT" || expected=1
    if [ -n "$REF" ]; then [ "$branch" = "$REF" ] || continue
    else case "$prs" in
      *[0-9]*) case "$prs" in *" $PR "*) ;; *) continue ;; esac ;;
      # GitHub lists no PR for a fork's run, so its branch and repository decide.
      *) [ "$branch" = "$head_branch" ] && [ "$repo" = "$head_repo" ] || continue ;;
    esac; fi
    if [ "$expected" = 0 ]; then
      OTHER="$OTHER $key,"
      [ -z "$REF" ] || continue
      case "$event" in schedule|workflow_dispatch) continue ;; esac
    fi
    listed "$key" "$keys" && continue
    keys="$keys$key"$'\n'; found="$found$key"$'\n'; ANY=1; before="$FAILED$CANCELLED"
    jobs=$(api "actions/runs/$id/jobs?filter=latest&per_page=100" '.jobs[]|[(.id|tostring),.name,.status,(.conclusion // ""),(.steps|length|tostring),.html_url]|join("\u001f")') || return 1
    if [ "$status" != completed ]; then
      [ "$status" != waiting ] || add ATTENTION "$path"
      BUSY=1; [ "$expected" = 0 ] || add PENDING "$path"
    fi
    run_lost="" lost_optional="" run_other="" list=0 good=0
    while IFS=$S read -r jid name status2 c steps w; do
      [ -n "$jid" ] || continue
      list=1
      if [ "$status2" = completed ] && [ "$steps" = 0 ]; then case "$c" in cancelled|failure)
        text=$(api "check-runs/$jid/annotations" '.[].message') || return 1
        case "$text" in
          *'not acquired by Runner'*) row "$name" "lost runner" "$w"
            if counts "$name"; then add run_lost "$name"; else add lost_optional "$name"; fi; continue ;;
          ?*) note "$name: $(printf '%s' "$text" | head -1)" ;;
        esac ;;
      esac; fi
      # A job may fail in a run that still succeeds (continue-on-error); as a
      # required check it still fails.
      if [ "$status$conclusion$c" = completedsuccessfailure ] && { [ -z "$REQUIRED" ] || ! counts "$name"; }; then
        row "$name" "failure, allowed by the workflow" "$w"; run_other=1; continue
      fi
      # A cancelled job is final only once its run is, so its cause shows first.
      if [ "$status" != completed ] && [ "$c" = cancelled ]; then row "$name" cancelled "$w"; add PENDING "$name"; continue; fi
      case "$c" in success) good=1 ;; cancelled|failure|timed_out|action_required) run_other=1 ;; esac
      judge "$name" "$status2" "$c" "$w"
    done <<< "$jobs"
    # An optional job without a runner matters only when nothing else in an
    # expected workflow succeeded.
    [ "$expected$good$run_lost" != 10 ] || run_lost=$lost_optional
    # A run can end without any job, such as one with an invalid workflow file,
    # and an expected workflow needs a success of its own.
    if [ "$status" = completed ] && [ -z "$run_lost" ] && { [ "$list" = 0 ] || { [ "$expected" = 1 ] && [ "$good" = 0 ]; }; }; then
      [ "$list" = 1 ] || row "$path" "$conclusion, no jobs" "$url"
      case "$conclusion" in
        action_required) add ATTENTION "$path" ;;
        cancelled) add CANCELLED "$path" ;;
        success|skipped|neutral) [ "$expected" = 0 ] || add SKIPPED "$path" ;;
        *) add FAILED "$path" ;;
      esac
    # Without required checks the run's own verdict counts too: a run can end
    # cancelled or failed although each finished job looks fine.
    elif [ "$status" = completed ] && [ -z "$run_lost$REQUIRED" ] && [ "$before" = "$FAILED$CANCELLED" ]; then
      case "$conclusion" in success|skipped|neutral) ;; cancelled) add CANCELLED "$path" ;; *) add FAILED "$path" ;; esac
    fi
    if [ -n "$run_lost" ]; then
      add LOST "$run_lost"
      if [ "$status" != completed ]; then :
      elif [ -z "$run_other" ]; then RERUN="$RERUN$id$S$attempt$S$created"$'\n'
      else add CANCELLED "$run_lost (no runner, beside another failure in the same run)"; fi
    fi
  done <<< "$runs"
  if [ -n "$PR" ]; then
    # Commit statuses, newest first; GitHub ignores case in their names. Only
    # the bot that posted one names its app.
    checks=$(api "commits/$HEAD_SHA/statuses?per_page=100" '.[]|[.context,(if .state=="pending" then "pending" else "completed" end),(if .state=="pending" then "" else .state end),(.target_url // ""),(.creator.login // "")]|join("\u001f")') || return 1
    keys=""
    while IFS=$S read -r name status c w app; do
      key=$(tr '[:upper:]' '[:lower:]' <<< "$name")
      [ -n "$name" ] && ! listed "$key" "$keys" || continue
      keys="$keys$key"$'\n'; ANY=1
      name=$(rule_spelling "$name" "$key")
      case "$app" in
        # A private app cannot be looked up, so it satisfies no rule that names an app.
        *'[bot]') app=$(gh api "apps/${app%"[bot]"}" --jq .id 2>"$ERR") || { grep -q 'HTTP 404' "$ERR" || return 1; app=unknown; } ;;
        *) app=user ;;
      esac
      judge "$name" "$status" "$c" "$w" "$app"
    done <<< "$checks"
    while IFS=$S read -r name app; do [ -z "$name" ] || seen "$name" "$app" || add MISSING "required check $name"; done <<< "$REQUIRED"
  fi
  while IFS= read -r w; do [ -z "$w" ] || listed "$w" "$found" || { add MISSING "$w"; ABSENT=1; }; done <<< "$WANT"
}

errors=0 wait=$INTERVAL absent_since=$START reran=" " refused=0
while :; do
  now=$(date +%s)
  RERUN=""
  if ! look; then
    errors=$((errors + 1))
    # Waiting cannot fix a bad login or a wrong name; everything else may pass.
    if grep -Eq 'HTTP 40[1349]|HTTP 422|gh auth login|Could not resolve to a' "$ERR" && ! grep -qi 'rate limit' "$ERR" && [ "$errors" -ge 3 ]; then
      ROWS=""; note "$(head -1 "$ERR")"; finish api-error "check the login, the repository and the number, then watch again"
    fi
    if [ "$now" -ge "$DEADLINE" ]; then ROWS=""; note "$(head -1 "$ERR")"; finish api-error "GitHub stayed unreachable; watch again"; fi
    sleep "$wait"; wait=$((wait * 2)); [ "$wait" -le 300 ] || wait=300
    continue
  fi
  errors=0 wait=$INTERVAL
  [ -z "$FAILED" ] || finish failed "read the log: gh run view <run id> --log-failed"
  [ -z "$ATTENTION" ] || finish action-required "a person must approve: $ATTENTION"
  if [ -n "$CANCELLED" ] && [ -z "$PENDING" ]; then finish cancelled "find out who or what cancelled it before a rerun"; fi

  while IFS=$S read -r id attempt created; do
    [ -n "$id" ] || continue
    age=$((now - created))
    more="more hosted runners are not coming soon: run \`gh run rerun $id --failed\` later, which works without this session, or use a self-hosted or paid runner"
    if [ "$attempt" -gt 50 ]; then finish retry-limit "GitHub allows 50 reruns of one run, and run $id has used them; push a new commit, or use a self-hosted or paid runner"; fi
    [ "$age" -lt $((RETRY_HOURS * 3600)) ] || { note "no runner for: $LOST (attempt $attempt, $((age / 3600)) h)"; finish retry-limit "$more"; }
    # GitHub may show the old attempt for a moment after a rerun.
    case "$reran" in *" $id:$attempt "*) continue ;; esac
    if gh run rerun "$id" --failed >/dev/null 2>"$ERR"; then
      refused=0 reran="$reran$id:$attempt "; echo "rerun: $id, attempt $((attempt + 1)): $LOST" >&2
    elif grep -q 'HTTP 4' "$ERR" && ! grep -Eqi 'rate limit|already running' "$ERR"; then
      refused=$((refused + 1))
      [ "$refused" -lt 3 ] || { note "GitHub refused the rerun: $(head -1 "$ERR")"; finish retry-limit "someone who may rerun it can run \`gh run rerun $id --failed\`"; }
    fi
  done <<< "$RERUN"

  if [ -n "$MISSING" ]; then
    # A required check may come from a job that a running workflow has not
    # reached yet; a missing workflow has no such excuse.
    [ "$BUSY" = 0 ] || [ -n "$ABSENT" ] || absent_since=$now
    if [ $((now - absent_since)) -ge "$GRACE" ]; then
      [ -z "$OTHER" ] || note "these ran instead:${OTHER%,}; write --expect FILE:EVENT only if that trigger is the one that should have run"
      finish not-started "CI did not start for: $MISSING. Ask the user to look at the Actions tab, where only a person can turn paused workflows back on. Do not merge or tag."
    fi
  elif [ -z "$PENDING$LOST" ]; then
    if [ -n "$SKIPPED" ]; then finish skipped "nothing ran for $SKIPPED, so it proves nothing; find out why"; fi
    if [ "$ANY" = 1 ] && { [ -n "$REQUIRED" ] || [ "$BUSY" = 0 ]; }; then finish passed; fi
    if [ "$ANY" = 0 ] && [ $((now - START)) -ge "$GRACE" ]; then
      if files=$(api "contents/.github/workflows?ref=$HEAD_SHA" '.[].name'); then
        note "workflows at this commit: $(printf '%s' "$files" | tr '\n' ' ')"
        finish none-expected "no workflow ran; confirm that none of these should have"
      elif grep -q 'HTTP 404' "$ERR"; then finish no-ci "this repository has no CI"
      fi
    fi
  fi
  [ "$now" -lt "$DEADLINE" ] || finish timed-out "still waiting for: ${PENDING:-$LOST}"
  sleep "$INTERVAL"
done
