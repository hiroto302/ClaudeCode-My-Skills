#!/bin/bash
# render.sh が描画した STAGE から、指定したファイルを対象リポジトリに適用する。
# sync / seed はコピー（上書き）、merge（.gitignore / .gitattributes）は対象に無い行だけを末尾に追記する。
# どのファイルを適用するかの判断（確認）は SKILL.md 側で済ませてから呼ぶ。
#
# usage: apply.sh --stage <dir> --target <repo> <相対パス>...
set -eu

STAGE= TARGET=
while [ $# -gt 0 ]; do
  case "$1" in
    --stage) STAGE=$2; shift 2 ;;
    --target) TARGET=$2; shift 2 ;;
    *) break ;;
  esac
done
[ -n "$STAGE" ] && [ -n "$TARGET" ] && [ $# -gt 0 ] || { echo "usage: apply.sh --stage <dir> --target <repo> <相対パス>..." >&2; exit 2; }

lines() { grep -v '^[[:space:]]*$' "$1" | grep -v '^#' | sort -u; }

for rel in "$@"; do
  src="$STAGE/$rel"
  dst="$TARGET/$rel"
  [ -f "$src" ] || { echo "error: STAGE に $rel が無い" >&2; exit 1; }
  case "$rel" in
    .gitignore|.gitattributes)
      if [ ! -e "$dst" ]; then
        cp "$src" "$dst"; echo "作成	$rel"
      else
        missing=$(comm -13 <(lines "$dst") <(lines "$src") || true)
        if [ -z "$missing" ]; then
          echo "変更なし	$rel"
        else
          { echo; echo "# ---- unity-init で追加 ----"; echo "$missing"; } >> "$dst"
          echo "追記	${rel}（$(echo "$missing" | wc -l | tr -d ' ') 行）"
        fi
      fi
      ;;
    *)
      mkdir -p "$(dirname "$dst")"
      if [ -e "$dst" ]; then verb=上書き; else verb=作成; fi
      cp "$src" "$dst"; echo "$verb	$rel"
      ;;
  esac
done
