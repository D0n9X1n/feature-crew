#!/usr/bin/env bash
# Fail unless the remote tag still points at the commit that was tested. A tag
# moved during the run, or a branch with the same name, must not be published.
set -euo pipefail
tag="${1:?usage: scripts/check-release-tag.sh <tag> <sha>}"
sha="${2:?usage: scripts/check-release-tag.sh <tag> <sha>}"
refs="$(git ls-remote origin "refs/tags/$tag" "refs/tags/$tag^{}")"
# An annotated tag also lists its commit as "<tag>^{}", which sorts last.
actual="$(printf '%s\n' "$refs" | tail -1 | cut -f1)"
if [ "$actual" != "$sha" ]; then
  echo "tag $tag points at ${actual:-nothing}, but $sha was tested" >&2
  exit 1
fi
echo "tag $tag points at the tested commit $sha"
