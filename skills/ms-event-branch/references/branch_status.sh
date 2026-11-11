#!/bin/bash
# ブランチ作成前の状態を読み取り専用で報告する (fetch は呼び出し側で先に行うこと)。
# 使い方: branch_status.sh <event-branch> [--remote origin] [--base main] [--dev-prefix dev/]
set -u
EVENT=""; REMOTE="origin"; BASE="main"; PREFIX="dev/"
while [ $# -gt 0 ]; do
  case "$1" in
    --remote) REMOTE="$2"; shift 2;;
    --base) BASE="$2"; shift 2;;
    --dev-prefix) PREFIX="$2"; shift 2;;
    *) EVENT="$1"; shift;;
  esac
done
[ -n "$EVENT" ] || { echo "ERROR: event branch name required" >&2; exit 2; }
DEV="${PREFIX}${EVENT}"
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "ERROR: not a git repository" >&2; exit 1; }
cd "$ROOT"
echo "REPO:$ROOT"
echo "CURRENT:$(git rev-parse --abbrev-ref HEAD)"
dirty=$(git status --porcelain --untracked-files=no | wc -l | tr -d ' ')
echo "DIRTY:$([ "$dirty" -gt 0 ] && echo yes || echo no)|TRACKED_CHANGES:$dirty"

local_sha=$(git rev-parse --verify -q "refs/heads/$BASE" || echo none)
remote_sha=$(git rev-parse --verify -q "refs/remotes/$REMOTE/$BASE" || echo none)
ff=unknown
if [ "$local_sha" != none ] && [ "$remote_sha" != none ]; then
  if [ "$local_sha" = "$remote_sha" ]; then ff=equal
  elif git merge-base --is-ancestor "$local_sha" "$remote_sha"; then ff=yes
  else ff=no; fi
  counts=$(git rev-list --left-right --count "$BASE...$REMOTE/$BASE")
  ahead=${counts%%	*}; behind=${counts##*	}
else
  ahead=?; behind=?
fi
echo "BASE:$BASE|LOCAL:${local_sha:0:8}|REMOTE:${remote_sha:0:8}|FF:$ff|AHEAD:$ahead|BEHIND:$behind"

exists() { git show-ref --verify --quiet "refs/heads/$1" && echo yes || echo no; }
rexists() { git show-ref --verify --quiet "refs/remotes/$REMOTE/$1" && echo yes || echo no; }
echo "EVENT:$EVENT|LOCAL:$(exists "$EVENT")|REMOTE:$(rexists "$EVENT")"
echo "DEV:$DEV|LOCAL:$(exists "$DEV")|REMOTE:$(rexists "$DEV")"

# プレフィックスと同名の単独ブランチ (例: dev) があると dev/... が作れない
stale="${PREFIX%/}"
if [ -n "$stale" ]; then
  if git show-ref --verify --quiet "refs/heads/$stale"; then
    ssha=$(git rev-parse --short "refs/heads/$stale")
    sdate=$(git log -1 --format=%ci "refs/heads/$stale")
    if [ "$remote_sha" != none ] && git merge-base --is-ancestor "refs/heads/$stale" "$remote_sha"; then merged=yes; else merged=no; fi
    echo "STALE_PREFIX_BRANCH:$stale|LOCAL:yes|SHA:$ssha|DATE:$sdate|MERGED_INTO_REMOTE_BASE:$merged"
  else
    echo "STALE_PREFIX_BRANCH:$stale|LOCAL:no"
  fi
  echo "STALE_PREFIX_BRANCH_REMOTE:$(rexists "$stale")"
fi
