---
name: ms-frame-preview
description: MirrorSnap の Photo Mode でフレーム PNG が撮影画像にどう合成されるかを、アプリと同じ CoreImage ロジックでオフライン生成して確認する。サンプル画像 (単色 / ガイド) をフレームに合成した JPEG と一覧シートを出力する。「/ms-frame-preview」「フレームのプレビューを見せて」と言った時にトリガーする。
allowed-tools: Bash, Read, AskUserQuestion
---

# ms-frame-preview

新しいフレームをアプリで撮影する前に、合成結果を Mac 上で確認するスキル。
`MSComposerPhoto` と同じ手順 (写真を aspect fill で outputSize に切り抜き → フレームを aspect fit で中央に重ねる → JPEG) を
`references/compose_preview.swift` (CoreImage) で再現する。撮影画像の代わりに単色やガイド付きのサンプル画像を使う。

## Trigger

ユーザーが `/ms-frame-preview [--frames <dir|png...>] [--output-size WxH] [--sample solid|guide|both] [--sample-color auto|red|#RRGGBB]` と入力した時、または「フレームのプレビューを見せて」等と依頼された時に実行する。

## Configuration

`~/.claude/skills/ms-photo-event/config.json` (共通。無ければ既定値): `previewBaseDir` (既定 `/tmp/ms-frame-preview`)。

## 引数と状態

| 名前 | 親から渡される場合 | 単独実行時の決め方 |
|------|-------------------|-------------------|
| `FRAME_NAMES[]` / `RESOURCE_SUBDIR` | 渡される | `--frames` 引数。無ければ `MSPhoto.swift` の `let frameNames = [ … ]` を Read して解析 |
| `OUTPUT_SIZE` | 渡される | `--output-size`。無ければ `MSPhoto.swift` の `frame.outputSize = CGSize(width: W, height: H)` を解析 |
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
| 1 | `### Step 1: 対象フレームの特定` | フレーム一覧 (名前 / パス / WxH)、outputSize、取得元 (引数 / MSPhoto.swift) |
| 2 | `### Step 2: プレビュー生成` | スクリプトの `FRAME:` / `OUTPUT:` / `WARN:` 行 |
| 3 | `### Step 3: プレビュー表示` | 開いたパス、Claude 自身の所見 |
| 4 | `### Step 4: 判定` | AskUserQuestion (OK / 素材を差し替える / 中止) |

## Workflow

### 0. 設定読み込み

config.json を読む (無ければ既定値)。`swift --version` が通ることを確認する (Xcode / Command Line Tools が必要)。

### 1. 対象フレームの特定

引数または `MSPhoto.swift` からフレーム名と outputSize を決め、PNG を解決して表にする。
`sips -g pixelWidth -g pixelHeight` でサイズを添える。outputSize の縦横比とフレームの縦横比が 0.5% 以上ずれていれば警告する (フレームの上下または左右に写真がはみ出して見える)。

### 2. プレビュー生成

```bash
mkdir -p "{PREVIEW_DIR}"
swift ~/.claude/skills/ms-frame-preview/references/compose_preview.swift \
  --frame "{png1}" --frame "{png2}" ... \
  --output-size {W}x{H} --out "{PREVIEW_DIR}" --sample both --sample-color auto
```

- **timeout: 120000ms** (初回はコンパイルに 10〜20 秒かかる)
- 出力: `{name}_solid.jpg` (単色サンプル) / `{name}_guide.jpg` (L / R / TOP ラベルとグリッド付き) / `contact_sheet.jpg` (一覧) / `index.html`
- `WARN:... has no transparent area` が出たら、そのフレームは写真を完全に覆う (透過窓がない) ことを強調して伝える
- `--sample-color auto` はフレームの平均色の補色を使う。フレームと似た色になって見づらい場合は `--sample-color red` や `#RRGGBB` で指定し直す

### 3. プレビュー表示

```bash
open "{PREVIEW_DIR}/contact_sheet.jpg"
open "{PREVIEW_DIR}"
```

加えて **Claude 自身が `contact_sheet.jpg` を Read ツールで読み**、以下の観点で所見を 1 行ずつ述べる:

- フレーム全体が切れずに収まっているか (上下左右にレターボックス = サンプル色の帯が出ていないか)
- 透過窓からサンプル画像が見えているか
- guide 画像で「L」が**右側**に出ているか (アプリは撮影画像を左右反転してから合成する。フレームは反転しない)
- 複数フレームで見た目の整合が取れているか

### 4. 判定

AskUserQuestion:

- 「OK (次へ進む)」
- 「素材を差し替える」: 親スキルから呼ばれている場合は Step 3 (ms-photo-frames) へ戻る。単独なら差し替え後に再実行を案内
- 「中止」

## Technical Notes

- **合成ロジックの出典**: `MirrorSnap/UI/Camera/MSImageUtil.swift` の `imageByCroppingToSize` (scale = max、中央、crop) と `ciImageWithCIImage` (scale = min、中央、`composited(over:)`)。`compose_preview.swift` はこの 2 関数を逐語的に移植している。アプリ側を変更したらスクリプトも追従させること
- **左右反転**: `MSCameraViewController.photoOutput` で撮影画像を水平反転してから合成する (`flipFrameWhenCapturing = false` なのでフレームは反転しない)。guide 画像のラベルが鏡像になるのは仕様
- **再現しないもの**: Metal の美肌 / 顔フィルタ、モノクロフィルタ、デコレーション (スタンプ / 文字)。フレームの位置とサイズの確認が目的
- **JPEG**: アプリは `jpegData(compressionQuality: 1.0)`。スクリプトは `NSBitmapImageRep` の `compressionFactor 1.0` で同等
- Pillow (Python) は未導入のため使わない。Swift スクリプトは追加インストール不要で動く
