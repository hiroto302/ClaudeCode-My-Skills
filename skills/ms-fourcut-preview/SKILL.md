---
name: ms-fourcut-preview
description: MirrorSnap の 4cut Mode でフレーム PNG に 4 枚の撮影画像がどう配置・合成されるかを、アプリ (MSComposerFourCut) と同じ CoreImage ロジックでオフライン生成して確認する。縦 1 列 (KG ハーフ) とセル矩形 (L 判 2x2 等) の両レイアウトに対応し、番号付きサンプル画像を合成した JPEG と一覧シートを出力する。「/ms-fourcut-preview」「4cut のプレビューを見せて」と言った時にトリガーする。
allowed-tools: Bash, Read, AskUserQuestion
---

# ms-fourcut-preview

新しい 4cut フレームをアプリで撮影する前に、合成結果を Mac 上で確認するスキル。
`MSComposerFourCut` の 2 つの経路を `references/compose_fourcut_preview.swift` (CoreImage) で再現する:
- `strip`: main の `compose()` (KG ハーフ縦 1 列。`drawableAreaSize` / `offsetY` / `marginY` と写真・フレームの重ね順)
- `grid`: `ms-fourcut-frames/references/fourcut_cell_layout.patch` で追加する `composeWithCellRects` (セル矩形 + 下地色、フレームが上)

撮影画像の代わりに **カット番号 1〜4 と L / R を描いたサンプル** を使い、並び順と左右反転も確認できる。

## Trigger

ユーザーが `/ms-fourcut-preview [--frames <png...>] [--layout strip|grid] [...]` と入力した時、または「4cut のプレビューを見せて」等と依頼された時に実行する。

## Configuration

`~/.claude/skills/ms-photo-event/config.json` (共通。無ければ既定値): `previewBaseDir` (既定 `/tmp/ms-frame-preview`)。

## 引数と状態

| 名前 | 親から渡される場合 | 単独実行時の決め方 |
|------|-------------------|-------------------|
| `FRAME_NAMES[]` / `RESOURCE_SUBDIR` | 渡される | `--frames` 引数。無ければ `MSFourCut.swift` の `let fourCutFrameNames = [ … ]` を Read して解析 |
| `RESULT_SIZE` / `OUTPUT_SIZE` | 渡される | `MSFourCut.swift` の `frame.resultSize = CGSize(...)` / `frame.outputSize = CGSize(...)` を解析 |
| `LAYOUT` | 渡される | `MSFourCut.swift` に `frame.fourCutCellRects = [` があれば `grid` (矩形と `frame.baseColor` を解析)。無ければ `strip` で、`MSComposerFourCut.swift` の `drawableAreaSize = CGSize(...)` / `offsetY = N` / `marginY = N` と、`composited(over:` の順序 (`translated.composited(over: frameImage)` = `photo-over`、`frameImage.composited(over: translated)` = `frame-over`) を解析 |
| `PREVIEW_DIR` | - | `{previewBaseDir}/{EVENT_BRANCH または日時}` |

フレーム名から PNG パスを解決する:

```bash
find MirrorSnap/Resources -name "{name}.png" -not -path "*/worktrees/*"
```

見つからない / 複数見つかる場合は一覧を表示して AskUserQuestion で選ぶ。

## 進捗表示ルール

各ステップで **必ず** `### Step {番号}: {ステップ名}` 形式のヘッダーと結果サマリーを表示すること。

| Step | ヘッダー | 表示内容 |
|------|---------|---------|
| 0 | `### Step 0: 設定読み込み` | previewBaseDir |
| 1 | `### Step 1: 対象フレームとレイアウトの特定` | フレーム一覧 (名前 / パス / WxH)、resultSize / outputSize、レイアウトと値、取得元 (引数 / Swift ファイル) |
| 2 | `### Step 2: プレビュー生成` | スクリプトの `LAYOUT:` / `FRAME:` / `OUTPUT:` / `WARN:` 行 |
| 3 | `### Step 3: プレビュー表示` | 開いたパス、Claude 自身の所見 |
| 4 | `### Step 4: 判定` | AskUserQuestion (OK / 素材を差し替える / レイアウト値を直す / 中止) |

## Workflow

### 0. 設定読み込み

config.json を読む (無ければ既定値)。`swift --version` が通ることを確認する (Xcode / Command Line Tools が必要)。

### 1. 対象フレームとレイアウトの特定

引数または Swift ファイルからフレーム名・サイズ・レイアウトを決め、PNG を解決して表にする。
`sips -g pixelWidth -g pixelHeight` でサイズを添える。
- フレーム PNG の実寸が `RESULT_SIZE` と違えば警告する (アプリはフレームを拡大縮小せず crop するのでずれる)
- `strip` で `(drawableH − 3·marginY)/4 : drawableW` と `outputSize` の比が 0.5% 以上ずれていれば警告する (下段ほど上にずれる)

### 2. プレビュー生成

```bash
mkdir -p "{PREVIEW_DIR}"
# strip
swift ~/.claude/skills/ms-fourcut-preview/references/compose_fourcut_preview.swift \
  --frame "{png1}" [--frame "{png2}" ...] --result-size {W}x{H} --output-size {W}x{H} \
  --layout strip --drawable {W}x{H} --offset-y {N} --margin-y {N} --order {photo-over|frame-over} \
  --out "{PREVIEW_DIR}" --sample both --sample-color auto --show-windows
# grid
swift ~/.claude/skills/ms-fourcut-preview/references/compose_fourcut_preview.swift \
  --frame "{png1}" [--frame "{png2}" ...] --result-size {W}x{H} \
  --layout grid --cell {x},{y},{w},{h} --cell ... --cell ... --cell ... [--base-color '#RRGGBB'] \
  --out "{PREVIEW_DIR}" --sample both --sample-color auto --show-windows
```

- **timeout: 120000ms** (初回はコンパイルに 10〜20 秒かかる)
- 出力: `{name}_solid.jpg` (カットごとに明度を変えた単色) / `{name}_guide.jpg` (番号 1〜4 + L / R / TOP + グリッド) / `{name}_windows.jpg` (セル矩形を緑線で重ねたもの) / `contact_sheet.jpg` / `index.html`
- `WARN:... has no transparent area` が `grid` または `frame-over` で出たら、そのフレームは写真を完全に覆う (透過窓がない) ので合成結果に写真が出ないことを強調する
- `--sample-color auto` はフレームの平均色の補色。見づらければ `red` や `#RRGGBB` で指定し直す

### 3. プレビュー表示

```bash
open "{PREVIEW_DIR}/contact_sheet.jpg"
open "{PREVIEW_DIR}"
```

加えて **Claude 自身が `contact_sheet.jpg` を Read ツールで読み**、以下の観点で所見を 1 行ずつ述べる:

- 4 カットすべてが窓に収まり、窓の縁に下地色や黒の隙間が出ていないか (`_windows.jpg` の緑線が窓を少し外側から囲んでいるか)
- 1 が左上 (strip なら最上段)、以降が行優先 (左上 → 右上 → 左下 → 右下) に並んでいるか。撮影順 = 配置順
- guide 画像で「L」が**右側**に出ているか (アプリは撮影画像を左右反転してから合成する。フレームは反転しない)
- 背景型 (写真が上) のとき、写真がフレームの文字やロゴを隠していないか
- 窓型 (フレームが上) のとき、窓の内側に食い込む装飾が写真の上に見えているか
- 複数フレームで見た目の整合が取れているか

### 4. 判定

AskUserQuestion:

- 「OK (次へ進む)」
- 「素材を差し替える」: 親スキルから呼ばれている場合は Step 3 (ms-fourcut-frames) へ戻る。単独なら差し替え後に再実行を案内
- 「レイアウト値を直す」: Other で新しい値 (strip: `WxH offsetY marginY`、grid: `x,y,w,h;…`) を受け取り、Step 2 から再生成する。親スキルから呼ばれている場合は確定した値を ms-fourcut-frames の Step 6 で再適用する
- 「中止」

## Technical Notes

- **合成ロジックの出典**: `strip` は `MirrorSnap/Composer/MSComposerFourCut.swift` の `compose()` (main)、`grid` は `fourcut_cell_layout.patch` の `composeWithCellRects` (BABYMONSTER ブランチ 3da6295a 由来)。`imageByCroppingToSize` は `MirrorSnap/UI/Camera/MSImageUtil.swift` から逐語移植。アプリ側を変更したらスクリプトも追従させること
- **frame_clear の省略**: アプリは各カットに `frame_clear.png` (透明) を `ciImageWithCIImage` で重ねるが、見た目に影響しないので省略している
- **左右反転**: `MSCameraViewController.photoOutput` で撮影画像を水平反転してから保存する (`flipFrameWhenCapturing = false` なのでフレームは反転しない)。guide 画像のラベルが鏡像になるのは仕様
- **再現しないもの**: Metal の美肌 / 顔フィルタ、モノクロフィルタ、デコレーション (スタンプ / 文字)、印刷時の 2 倍拡大。位置とサイズの確認が目的
- **JPEG**: アプリは `jpegData(compressionQuality: 1.0)`。スクリプトは `NSBitmapImageRep` の `compressionFactor 1.0` で同等
- Pillow (Python) は未導入のため使わない。Swift スクリプトは追加インストール不要で動く
