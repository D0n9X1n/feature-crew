#!/usr/bin/env bash
# Tag the current head of main as "v" + the plugin.json version and start the
# release workflow. Run by .github/workflows/cut-release.yml.
#
# A tag pushed with GITHUB_TOKEN starts no workflow, but a workflow_dispatch
# call does, so the release is dispatched on the new tag.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
: "${GITHUB_SHA:?}" "${GITHUB_REPOSITORY:?}"
refuse() { echo "::error::$1" >&2; exit 1; }

version="$(python3 -c 'import json; print(json.load(open(".claude-plugin/plugin.json"))["version"])')"
tag="v$version"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || refuse "plugin.json version $version is not MAJOR.MINOR.PATCH"

require_head() {
  [ "$(git ls-remote origin refs/heads/main | cut -f1)" = "$GITHUB_SHA" ] \
    || refuse "main is not at $GITHUB_SHA; run this again on its head"
}
require_head

gh api "repos/$GITHUB_REPOSITORY/commits/$GITHUB_SHA/pulls" | python3 -c '
import json, sys
ok = any(p.get("merged_at") and p.get("merge_commit_sha") == sys.argv[1] and p["base"]["ref"] == "main" for p in json.load(sys.stdin))
sys.exit(0 if ok else 1)' "$GITHUB_SHA" || refuse "$GITHUB_SHA is not the merge commit of a merged pull request"

gh api "repos/$GITHUB_REPOSITORY/actions/workflows/test.yml/runs?head_sha=$GITHUB_SHA&event=push&branch=main" | python3 -c '
import json, sys
ok = any(r["event"] == "push" and r["head_branch"] == "main" and r["head_sha"] == sys.argv[1] and r["conclusion"] == "success" for r in json.load(sys.stdin)["workflow_runs"])
sys.exit(0 if ok else 1)' "$GITHUB_SHA" || refuse "the test workflow has not passed on main at $GITHUB_SHA"

# List instead of viewing one: a failed lookup must not read as "not released".
releases="$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases" --jq '.[].tag_name')" \
  || refuse "could not list the releases"
if grep -qxF -- "$tag" <<< "$releases"; then
  refuse "$tag is already released; bump the version in .claude-plugin/plugin.json"
fi
require_head
# An existing tag on this commit means an earlier run stopped before the
# release started, so carry on. A tag on another commit is never moved.
if [ -n "$(git ls-remote origin "refs/tags/$tag")" ]; then
  bash scripts/check-release-tag.sh "$tag" "$GITHUB_SHA" || refuse "$tag already exists on another commit"
else
  git push origin "$GITHUB_SHA:refs/tags/$tag"
fi
gh workflow run release.yml --ref "$tag"
echo "started the release workflow for $tag at $GITHUB_SHA"
