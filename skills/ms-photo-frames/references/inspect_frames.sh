#!/bin/bash
# フレーム PNG を検査し、1 ファイル 1 行の KEY:value|... 形式で出力する (sips のみ使用)。
#
# 使い方:
#   inspect_frames.sh <dir> [--slug <slug>] [--prefix frame] [--force-rename] [--pbxproj <path>] [--resources <dir>] [--max-long-side 2048]
#
# 出力:
#   FILE:<path>|NAME:<basename>|W:|H:|ALPHA:yes/no|RATIO:<w/h>|DUP:yes/no|VALID:yes|<reason>|NEWNAME:<basename>
#   SUMMARY:count=|valid=|uniform_ratio=yes/no|proposed_output=WxH|normalized=yes/no
#
# 検証規則:
#   - 拡張子 .png のみ (大文字 .PNG も可、NEWNAME では .png に揃える)
#   - basename は [A-Za-z0-9_]+ (pbxproj でクォート不要にするため)。不正なら <prefix>_<slug>_NN に正規化
#     (--prefix の既定は frame。--force-rename を付けると有効な名前でも全ファイルを <prefix>_<slug>_NN に揃える)
#   - ALPHA=no は警告 (透過がないと写真が隠れる)。VALID は yes のまま、理由を WARN に出す
#   - DUP: pbxproj に同名登録があるか、Resources 配下に同名ファイルがあるか
#   - 全ファイルの縦横比が 0.5% 以内で一致しなければ uniform_ratio=no (outputSize はモードに 1 つ)
set -u

DIR=""; SLUG="frame"; PREFIX="frame"; FORCE_RENAME=no; PBXPROJ="MirrorSnap.xcodeproj/project.pbxproj"; RESOURCES="MirrorSnap/Resources"; MAX_LONG=2048
while [ $# -gt 0 ]; do
  case "$1" in
    --slug) SLUG="$2"; shift 2;;
    --prefix) PREFIX="$2"; shift 2;;
    --force-rename) FORCE_RENAME=yes; shift;;
    --pbxproj) PBXPROJ="$2"; shift 2;;
    --resources) RESOURCES="$2"; shift 2;;
    --max-long-side) MAX_LONG="$2"; shift 2;;
    -*) echo "ERROR: unknown option $1" >&2; exit 2;;
    *) DIR="$1"; shift;;
  esac
done
[ -d "$DIR" ] || { echo "ERROR: directory not found: $DIR" >&2; exit 1; }

# 入力ファイル一覧 (名前順)
FILES=()
while IFS= read -r f; do FILES+=("$f"); done < <(find "$DIR" -maxdepth 1 -type f \( -iname '*.png' \) | sort)
[ ${#FILES[@]} -gt 0 ] || { echo "ERROR: no png files in $DIR" >&2; exit 1; }

# スラッグは小文字英数字とアンダースコアに正規化
SLUG=$(echo "$SLUG" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9_]+/_/g; s/^_+|_+$//g')
[ -n "$SLUG" ] || SLUG="frame"
echo "$PREFIX" | grep -Eq '^[A-Za-z0-9_]+$' || { echo "ERROR: --prefix must match [A-Za-z0-9_]+: $PREFIX" >&2; exit 2; }

count=0; valid=0; normalized=no; first_ratio=""; uniform=yes; maxw=0; maxh=0; idx=0
for f in "${FILES[@]}"; do
  count=$((count+1)); idx=$((idx+1))
  base=$(basename "$f"); name="${base%.*}"
  w=$(sips -g pixelWidth "$f" 2>/dev/null | awk '/pixelWidth/{print $2}')
  h=$(sips -g pixelHeight "$f" 2>/dev/null | awk '/pixelHeight/{print $2}')
  alpha=$(sips -g hasAlpha "$f" 2>/dev/null | awk '/hasAlpha/{print $2}')
  reason=""
  if [ -z "$w" ] || [ -z "$h" ]; then
    echo "FILE:$f|NAME:$name|W:?|H:?|ALPHA:?|RATIO:?|DUP:?|VALID:unreadable|NEWNAME:"
    continue
  fi
  ratio=$(awk -v w="$w" -v h="$h" 'BEGIN{printf "%.4f", w/h}')
  [ "$alpha" = "yes" ] && alpha=yes || alpha=no
  # 名前検証と正規化
  newname="$base"
  if [ "$FORCE_RENAME" = yes ] || ! echo "$name" | grep -Eq '^[A-Za-z0-9_]+$'; then
    newname=$(printf '%s_%s_%02d.png' "$PREFIX" "$SLUG" "$idx"); normalized=yes
  elif [ "$base" != "$name.png" ]; then
    newname="$name.png"; normalized=yes
  fi
  # 重複チェック (pbxproj 登録名 / Resources 配下の同名ファイル)
  dup=no
  chk="${newname%.*}"
  if [ -f "$PBXPROJ" ] && grep -q "/\* $chk.png \*/" "$PBXPROJ"; then dup=yes; fi
  if [ -d "$RESOURCES" ] && [ -n "$(find "$RESOURCES" -name "$chk.png" -not -path '*/worktrees/*' 2>/dev/null | head -1)" ]; then dup=yes; fi
  # 比率の一致
  if [ -z "$first_ratio" ]; then first_ratio="$ratio"; else
    if awk -v a="$first_ratio" -v b="$ratio" 'BEGIN{d=a-b; if(d<0)d=-d; exit !(d/a>0.005)}'; then uniform=no; fi
  fi
  [ "$w" -gt "$maxw" ] && maxw=$w; [ "$h" -gt "$maxh" ] && maxh=$h
  v=yes
  [ "$dup" = yes ] && { v="duplicate-name"; }
  [ "$alpha" = no ] && reason="WARN:no-alpha"
  [ "$v" = yes ] && valid=$((valid+1))
  echo "FILE:$f|NAME:$name|W:$w|H:$h|ALPHA:$alpha|RATIO:$ratio|DUP:$dup|VALID:$v${reason:+|$reason}|NEWNAME:$newname"
done

# outputSize 提案: 正方形 -> 2000x2000 / 長辺 <= MAX -> 実寸 / それ以上 -> 長辺 MAX で短辺を偶数に丸める
proposed=""
if [ "$uniform" = yes ] && [ "$maxw" -gt 0 ]; then
  if [ "$maxw" -eq "$maxh" ]; then proposed="2000x2000"
  elif [ "$maxw" -le "$MAX_LONG" ] && [ "$maxh" -le "$MAX_LONG" ]; then proposed="${maxw}x${maxh}"
  else
    proposed=$(awk -v w="$maxw" -v h="$maxh" -v m="$MAX_LONG" 'BEGIN{
      if (w>=h){nw=m; nh=int(h*m/w+0.5)} else {nh=m; nw=int(w*m/h+0.5)}
      if (nw%2) nw++; if (nh%2) nh++; printf "%dx%d", nw, nh}')
  fi
fi
echo "SUMMARY:count=$count|valid=$valid|uniform_ratio=$uniform|proposed_output=${proposed:-none}|normalized=$normalized"
