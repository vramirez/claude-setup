#!/usr/bin/env bash
# Replays every open PR stacked on a squash-merged PR onto the base branch, so
# each PR lists only its own commits. A squash leaves the parent's original
# commits in the child, and merging the base in cannot remove them.
#
# Each rebuilt head must have the tree of merge(base, old head), so the code
# does not change. Conflicted files take the old head's version; whatever the
# cherry-picks miss (old merge resolutions) lands in one final commit. The push
# is lease-checked against the old head. A PR that cannot be rebuilt is
# skipped with a message; the others still go. Stacks deeper than one level are
# restacked onto their rebuilt parent.
#
# Usage: restack-after-squash.sh <merged-pr> [--dry-run]
set -euo pipefail

die() { echo "restack: $*" >&2; exit 1; }
merged=${1:?usage: restack-after-squash.sh <merged-pr> [--dry-run]}
dry=${2:-}

[ "$(gh pr view "$merged" --json state -q .state)" = MERGED ] || die "#$merged is not merged"
base=origin/$(gh pr view "$merged" --json baseRefName -q .baseRefName)
git fetch -q origin
open=$(gh pr list --state open --limit 100 --json number,headRefName,headRefOid \
  -q '.[]|"\(.number) \(.headRefName) \(.headRefOid)"')
declare -A done_prs

# First of $1 (newest first) that is an ancestor of $2.
newest_contained() {
  local c
  while read -r c; do
    [ -n "$c" ] && git cat-file -e "$c^{commit}" 2>/dev/null \
      && git merge-base --is-ancestor "$c" "$2" && { echo "$c"; return 0; }
  done <<< "$1"
  return 1
}

# True when another pending PR that also carries $3 sits under PR $1 (head $2):
# PR $1 is restacked once that one is.
has_open_parent() {
  local n h
  while read -r n _ h; do
    { [ "$n" = "$1" ] || [ -n "${done_prs[$n]:-}" ]; } && continue
    [ "$h" != "$2" ] && git merge-base --is-ancestor "$h" "$2" 2>/dev/null \
      && newest_contained "$3" "$h" >/dev/null && return 0
  done <<< "$open"
  return 1
}

rebuild() {
  local num=$1 branch=$2 old=$3 cut=$4 onto=$5 expected wt c f new
  expected=$(git merge-tree --write-tree "$onto" "$old") \
    || die "#$num: its head conflicts with $onto; merge by hand first"
  wt=$(mktemp -d)
  # shellcheck disable=SC2064  # expand now: $wt is local and gone when the trap fires
  trap "git worktree remove --force '$wt' 2>/dev/null || true" EXIT
  git worktree add -q --detach "$wt" "$onto"
  for c in $(git rev-list --reverse --no-merges "$old" "^$cut" "^$onto"); do
    git -C "$wt" cherry-pick "$c" >/dev/null 2>&1 && continue
    for f in $(git -C "$wt" diff --name-only --diff-filter=U); do
      git -C "$wt" checkout "$old" -- "$f" 2>/dev/null || git -C "$wt" rm -q -- "$f"
    done
    GIT_EDITOR=true git -C "$wt" cherry-pick --continue >/dev/null 2>&1 \
      || git -C "$wt" cherry-pick --skip
  done
  if [ "$(git -C "$wt" rev-parse 'HEAD^{tree}')" != "$expected" ]; then
    git -C "$wt" read-tree -u --reset "$expected"
    git -C "$wt" commit -q -m "Restack: keep earlier merge resolutions"
  fi
  [ "$(git -C "$wt" rev-parse 'HEAD^{tree}')" = "$expected" ] || die "#$num: tree mismatch"
  new=$(git -C "$wt" rev-parse HEAD)
  echo "#$num $branch: $(git rev-list --count "$onto..$new") commits, ${old:0:8} -> ${new:0:8}, tree ${expected:0:8} unchanged" >&2
  if [ "$dry" = --dry-run ]; then
    echo "  dry run: not pushed" >&2
  else
    git push -q --force-with-lease="refs/heads/$branch:$old" origin "$new:refs/heads/$branch"
  fi
  echo "$new"
}

# Restack each pending PR that carries a commit of $1 (newest first) onto $2.
restack() {
  local parents=$1 onto=$2 num branch head cut new
  while read -r num branch head; do
    [ -n "$num" ] && [ -z "${done_prs[$num]:-}" ] || continue
    cut=$(newest_contained "$parents" "$head") || continue
    has_open_parent "$num" "$head" "$parents" && continue
    done_prs[$num]=1
    new=$(rebuild "$num" "$branch" "$head" "$cut" "$onto") || { echo "#$num skipped" >&2; continue; }
    restack "$(git rev-list --no-merges "$head" "^$base")" "$new"
  done <<< "$open"
}

restack "$(gh pr view "$merged" --json commits -q '.commits|reverse|.[].oid')" "$base"
[ ${#done_prs[@]} -gt 0 ] || echo "No open PR carries #$merged's commits." >&2
