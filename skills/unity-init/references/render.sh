#!/bin/bash
# unity-init のテンプレートを一時ディレクトリ（STAGE）に描画し、対象リポジトリとの差分を分類して表にする。
# 対象リポジトリには一切書かない。適用は apply.sh で行う。
#
# usage: render.sh --target <repo> --root-ns <NS> --product <name> [--unity-version <v>] [--tags r3,unitask,dotween,recorder,sre,test-sheet]
#
# 出力: 1 ファイル 1 行の "STATUS<TAB>CLASS<TAB>PATH"、最後に "STAGE:<dir>"
#   STATUS: NEW（対象に無い）/ SAME / DIFF / MISSING:n（merge クラス。対象に無いテンプレート行の数）
#   CLASS:  sync（テンプレートが正）/ seed（無いときだけ作る）/ merge（足りない行を追記）
set -u

SKILL_DIR=$(cd "$(dirname "$0")/.." && pwd)
TEMPLATES="$SKILL_DIR/templates"

usage() {
  echo "usage: render.sh --target <repo> --root-ns <NS> --product <name> [--unity-version <v>] [--tags a,b,c]" >&2
  exit 2
}

TARGET= ROOT_NS= PRODUCT= UNITY_VERSION= TAGS=
while [ $# -gt 0 ]; do
  case "$1" in
    --target) TARGET=$2; shift 2 ;;
    --root-ns) ROOT_NS=$2; shift 2 ;;
    --product) PRODUCT=$2; shift 2 ;;
    --unity-version) UNITY_VERSION=$2; shift 2 ;;
    --tags) TAGS=$2; shift 2 ;;
    *) usage ;;
  esac
done
[ -n "$TARGET" ] && [ -n "$ROOT_NS" ] && [ -n "$PRODUCT" ] || usage

if [ ! -f "$TARGET/ProjectSettings/ProjectVersion.txt" ]; then
  echo "error: $TARGET は Unity プロジェクトではありません（ProjectSettings/ProjectVersion.txt が無い）" >&2
  exit 1
fi
if [ -z "$UNITY_VERSION" ]; then
  UNITY_VERSION=$(sed -n 's/^m_EditorVersion: *//p' "$TARGET/ProjectSettings/ProjectVersion.txt" | tr -d '\r')
fi
case "$ROOT_NS$PRODUCT$UNITY_VERSION" in
  *[/\|]*) echo "error: 値に / や | は使えません" >&2; exit 1 ;;
esac
TAGLIST=",$TAGS,"

# 条件ブロック {{#tag}}…{{/tag}}（tag 選択時だけ残す）/ {{#!tag}}…{{/!tag}}（非選択時だけ残す）を解決し、プレースホルダを置換する
render_file() { # src dest
  mkdir -p "$(dirname "$2")"
  case "$1" in
    *.xlsx|*.png|*.jpg) cp "$1" "$2" ;;
    *)
      awk -v tags="$TAGLIST" '
        /^\{\{#!?[a-z0-9-]+\}\}$/ { t=$0; neg=(t ~ /#!/); gsub(/[{}#!]/, "", t); on=index(tags, "," t ",")>0; skip=(neg ? on : !on); next }
        /^\{\{\/!?[a-z0-9-]+\}\}$/ { skip=0; next }
        !skip { print }' "$1" \
      | sed -e "s|{{ROOT_NAMESPACE}}|$ROOT_NS|g" -e "s|{{PRODUCT_NAME}}|$PRODUCT|g" -e "s|{{UNITY_VERSION}}|$UNITY_VERSION|g" > "$2"
      [ -x "$1" ] && chmod +x "$2"
      ;;
  esac
}

STAGE=$(mktemp -d)
for tag in base $(echo "$TAGS" | tr ',' ' '); do
  dir="$TEMPLATES/$tag"
  [ -d "$dir" ] || continue
  while IFS= read -r src; do
    rel=${src#"$dir"/}
    rel=${rel//\{\{ROOT_NAMESPACE\}\}/$ROOT_NS}
    render_file "$src" "$STAGE/$rel"
  done < <(find "$dir" -type f ! -name .DS_Store | sort)
done

# プレースホルダの置換漏れ・ブロックの閉じ忘れを検出する
left=$(grep -rlI '{{' "$STAGE" || true)
if [ -n "$left" ]; then
  echo "error: 置換されていない {{ が残っています:" >&2
  echo "$left" | sed "s|^$STAGE/|  |" >&2
  rm -rf "$STAGE"
  exit 1
fi

classify() {
  case "$1" in
    CLAUDE.md|Docs/Libraries.md|Assets/*|Docs/Test/TestCases.yaml|.claude/skills/test-sheet/mcp-snippets.md|.claude/skills/test-sheet/mcp/*) echo seed ;;
    .gitignore|.gitattributes) echo merge ;;
    *) echo sync ;;
  esac
}
# 空行とコメント行を除いた行の集合（merge クラスの比較用）
lines() { grep -v '^[[:space:]]*$' "$1" | grep -v '^#' | sort -u; }

while IFS= read -r f; do
  rel=${f#"$STAGE"/}
  cls=$(classify "$rel")
  tgt="$TARGET/$rel"
  if [ ! -e "$tgt" ]; then
    st=NEW
  elif [ "$cls" = merge ]; then
    n=$(comm -13 <(lines "$tgt") <(lines "$f") | wc -l | tr -d ' ')
    st="MISSING:$n"
  elif cmp -s "$f" "$tgt"; then
    st=SAME
  else
    st=DIFF
  fi
  printf '%s\t%s\t%s\n' "$st" "$cls" "$rel"
done < <(find "$STAGE" -type f | sort)
echo "STAGE:$STAGE"
