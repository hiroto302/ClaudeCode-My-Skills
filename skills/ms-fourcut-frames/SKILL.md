---
name: ms-fourcut-frames
description: MirrorSnap の 4cut Mode (MSFourCut) のフレーム PNG とサムネイルを差し替え、project.pbxproj への登録・MSFourCut.swift の fourCutFrameNames / thumbFrameNames / outputSize / resultSize / printerType・MSComposerFourCut.swift のレイアウト (縦 1 列の定数、または 2x2 等のセル矩形経路の追加)・eventCode 等のイベント設定をまとめて適用する。KG ハーフ / L 判の判別と透過窓からのレイアウト自動検出を行う。「/ms-fourcut-frames」「4cut のフレームを差し替えて」と言った時にトリガーする。
allowed-tools: Bash, Read, Edit, AskUserQuestion
---

# ms-fourcut-frames

4cut Mode (`MSFourCut`) 用の新しいフレーム PNG をリポジトリに取り込み、必要なコード変更を適用するスキル。
`ms-fourcut-event` (親) の Step 3 として呼ばれるほか、単独でも実行できる。
Photo Mode 用の `ms-photo-frames` と同じ工程構成で、検査 / pbxproj 登録のスクリプトはそちらの `references/` を共用する。

Photo Mode と違う点:
- フレームは **カード (合成の背景 / 印刷用) とサムネイル (選択画面 / 撮影画面の見本) のペア**。配列は `MSFourCut.createFrames()` の `fourCutFrameNames` と `thumbFrameNames` (`MirrorSnap/Utilities/Helper/Normal/MSFourCut.swift`)
- サイズは 2 つ: `outputSize` = 1 カットの切り抜き (カメラプレビューの縦横も決める) / `resultSize` = 最終画像 = **フレーム PNG の実寸** (合成時にフレームは拡大縮小されず、原点に置いて resultSize で crop されるだけ)
- 4 枚の配置は `MirrorSnap/Composer/MSComposerFourCut.swift` が決める。main には **KG ハーフ縦 1 列の経路しか無い** (`printerType == .MSPrinterTypeMitsubishiCpD90D_KG_Half` のときだけ `drawableAreaSize 555x1540 / offsetY 20 / marginY 20`。他の printerType では 0 除算)。L 判や 2x2 は `references/fourcut_cell_layout.patch` でセル矩形経路を追加する
- PNG は `Bundle.main.path(forResource:ofType:)!` と `MSFrame.loadImages` の `path!` で解決される。pbxproj に未登録だと **`createFrames()` の時点でクラッシュ**する

## Trigger

ユーザーが `/ms-fourcut-frames <素材フォルダ> [--event-code <code>] [--subdir <Name>] [--no-commit]` と入力した時、または「4cut のフレームを差し替えて」等と依頼された時に実行する。

## Configuration

`~/.claude/skills/ms-photo-event/config.json` (スキル家族で共通。無ければ既定値):

| キー | デフォルト | 説明 |
|------|-----------|------|
| `fourCutFramesRoot` | `MirrorSnap/Resources/Frames/FourCut` | 素材のコピー先の親ディレクトリ |
| `fourCutGroupUuid` | `FBB139622D915ABC0014748C` | 上記に対応する pbxproj の PBXGroup (`Resources/Frames/FourCut`) |
| `fourCutBleed` | `2` | 写真を窓より何 px 大きくするか (フレームを上に重ねるとき窓の縁に隙間が出ないようにする) |
| `maxOutputLongSide` | `2048` | フレーム PNG の長辺上限。超える場合はコピー時に縮小する |

## 引数と状態

| 名前 | 親から渡される場合 | 単独実行時の決め方 |
|------|-------------------|-------------------|
| `FRAME_SRC_DIR` | 渡される | 第 1 引数。無ければ AskUserQuestion (Other でパス入力) |
| `EVENT_BRANCH` / `DEV_BRANCH` | 渡される | `git rev-parse --abbrev-ref HEAD`。`dev/` で始まらなければ AskUserQuestion「このブランチで続行」/「中止」 |
| `EVENT_DATE` | 渡される | `EVENT_BRANCH` の先頭 6 桁。取れなければ `date +%y%m%d` |
| `EVENT_CODE` | 渡される | `--event-code`、無ければ Step 2 で質問 |
| `RESOURCE_SUBDIR` | 渡される | `--subdir`、無ければ EVENT_NAME から英数字以外を除き先頭を大文字に (例: `261111_alcon` → `Alcon`) |
| `NO_COMMIT` | 親は常に `--no-commit` | `--no-commit` 指定時 true |

終了時に `FRAME_NAMES[]` / `THUMB_NAMES[]` / `RESULT_SIZE` / `OUTPUT_SIZE` / `PRINTER` / `LAYOUT` / `RESOURCE_SUBDIR` / `EVENT_CODE` / 変更ファイル一覧を表で出力する。
`LAYOUT` は `strip` なら `drawable WxH / offsetY / marginY / order`、`grid` なら `cells (x,y,w,h ×4) / baseColor`。

## 進捗表示ルール

各ステップで **必ず** `### Step {番号}: {ステップ名}` 形式のヘッダーと結果サマリーを表示すること。

| Step | ヘッダー | 表示内容 |
|------|---------|---------|
| 0 | `### Step 0: 設定読み込みとブランチ確認` | 現在のブランチ、EVENT_BRANCH、fourCutFramesRoot |
| 1 | `### Step 1: 素材 PNG の検査` | フレーム / サムネイルの表、用紙とレイアウトの判別、窓の検出結果 |
| 2 | `### Step 2: 自動化項目の決定` | AskUserQuestion (printer / layout / outputSize / eventCode / 任意項目) |
| 3 | `### Step 3: 確認` | AskUserQuestion (適用する / 内容を変更する / キャンセル) |
| 4 | `### Step 4: 素材をコピー` | コピー先と登録名 (縮小した場合はその旨) |
| 5 | `### Step 5: project.pbxproj に登録` | dry-run の挿入計画 → 適用行数 → verify 結果 |
| 6 | `### Step 6: 自動化項目の適用` | 項目ごとに `#### 6-x {項目}` で Edit / パッチ内容 |
| 7 | `### Step 7: 検証` | pbxproj パース結果、`git diff --stat` |
| 8 | `### Step 8: コミット確認` | diff 要約 + コミットメッセージ案、AskUserQuestion。`--no-commit` 時はスキップ |

## Workflow

### 0. 設定読み込みとブランチ確認

config.json を読む。`git rev-parse --abbrev-ref HEAD` で現在のブランチを確認し、
`dev/` で始まらなければ AskUserQuestion で続行可否を聞く (`main` 上なら**続行させない**)。
`swift --version` が通ることも確認する (検出スクリプトに必要)。

### 1. 素材 PNG の検査

**1-a. フレームとサムネイルの振り分け**

素材フォルダの PNG を次の規則で分ける。名前に `thumb` (大文字小文字問わず) を含む、または `thumb/` サブフォルダにあるものをサムネイル、それ以外をフレーム (カード)。
振り分け結果を表にして AskUserQuestion で確認する (「この振り分けで進む」/「Other で修正」)。サムネイルが 1 枚も無ければ**フレーム自身をサムネイルに使う** (UMAJO 案件と同じ)。枚数がフレームと合わない場合は 1 枚目で埋めるか確認する。

**1-b. 名前 / サイズ検査** (スクリプトは ms-photo-frames のものを共用)

```bash
# フレーム
bash ~/.claude/skills/ms-photo-frames/references/inspect_frames.sh "{フレームのフォルダ}" \
  --slug "4cut_{EVENT_NAME}" --force-rename
# サムネイル (あれば)
bash ~/.claude/skills/ms-photo-frames/references/inspect_frames.sh "{サムネイルのフォルダ}" \
  --slug "4cut_{EVENT_NAME}" --prefix thumb --force-rename
```

登録名は常に `frame_4cut_<slug>_NN` / `thumb_4cut_<slug>_NN` になる (`--force-rename`)。
`NN` はフォルダ内の並び順なので、**フレームとサムネイルが同じフォルダに混在する場合は、一時フォルダ (`mktemp -d`) にフレームだけ / サムネイルだけをコピーしてから検査する** (そうしないと番号が飛ぶ)。

| 判定 | 対応 |
|------|------|
| `VALID:unreadable` | 除外して警告 |
| `DUP:yes` | 同名が pbxproj / Resources に既にある。slug を変えるか確認 |
| `WARN:no-alpha` | **Photo と意味が違う**。4cut では「透過窓が無い背景型 (写真を上に重ねる)」の可能性があるだけなので、判定は 1-d の検出結果に従う |
| `uniform_ratio=no` (フレーム側) | 縦横比の違うフレームが混在。resultSize はモードに 1 つなので**中止**し、素材の整理を依頼 |
| `proposed_output` | 使わない (Photo 用の提案) |

サムネイルはフレームと同サイズでなくてもよい (aspect fit で表示される)。

**1-c. 用紙とレイアウトの判別** (フレームの `W:` / `H:` から)

| 比率 w/h (±1%) | 提案 printerType | 提案レイアウト |
|---|---|---|
| 0.336 (603/1795) | `.MSPrinterTypeMitsubishiCpD90D_KG_Half` | `strip` (縦 1 列、既存経路) |
| 0.700 (1008/1440) | `.MSPrinterTypeMitsubishiCpD90D_L` | `grid` (セル矩形経路、パッチ適用) |
| 0.671 (1205/1795) | `.MSPrinterTypeMitsubishiCpD90D_KG` | `grid` |
| それ以外 | Step 2 で質問 | Step 2 で質問 |

`strip` を提案した場合でも、1-d で窓が「4 行 1 列」に並んでいなければ `grid` を提案する (セル矩形経路は printerType に依存しない)。

**1-d. 透過窓の検出** (フレームごと)

```bash
swift ~/.claude/skills/ms-fourcut-frames/references/detect_windows.swift --frame "{png}" --bleed {fourCutBleed}
```

- **timeout: 120000ms** (初回はコンパイルに 10〜20 秒)
- `DETECT:none|reason=no-alpha` → **背景型** (透過窓なし)。`strip` なら写真を上に重ねる main 既定の順序のまま、レイアウト値はユーザー入力 (既定値 555x1540 / 20 / 20 のままも可)。`grid` なら cellRects をユーザー入力 (`x,y,w,h` ×4、左上原点)
- `DETECT:none|reason=found=N` → 窓が 4 つに分かれていない。`WINDOW:` 行を表示し、ユーザー入力に切り替えるか素材を直すか確認
- 検出できた場合 → **窓型** (フレームを写真の上に重ねる)。`GRID:` / `CELL:` / `LAYOUT:` / `BASECOLOR:` を表にする
  - `CELLS:regularized=yes` は装飾が窓の縁に食い込んで実測が欠けた窓があり、同じ行 / 列の範囲に揃えたことを示す。フレームは写真の上に重なるので窓より大きいセルは不透明部分に隠れて害がない旨を添える
  - `LAYOUT:` の `centered=no` は strip 経路 (常に水平中央に置く) で再現できないので `grid` を勧める。`adjusted=yes` は 4 で割り切るために drawableH を最大 3px 広げたことを示す
  - `BASECOLOR:` の `share` が小さい (グラデーション地など) 場合は参考値として扱い、Step 2 で色を聞く
- 複数フレームで検出値が食い違う場合は一覧を表示して 1 組を選ばせる (レイアウトはモードに 1 組。`baseColor` だけはフレームごとに持てる)

**1-e. サイズ**

- `RESULT_SIZE` = フレーム PNG の実寸。長辺が `maxOutputLongSide` を超える場合は **Step 4 で縮小コピーし、検出 (1-d) も縮小後の一時ファイルに対して行う** (`sips -Z {maxOutputLongSide} "{src}" --out "{tmp}"`)
- `strip` の `OUTPUT_SIZE` 提案 = `LAYOUT:` の `cell` (drawableW × (drawableH − 3·marginY)/4) × k。k = 2 (resultSize の幅 ≤ 800) / 1 (それ以上)。**丸めない** (比がセルとずれると `scale = min(...)` で縮んだ分だけ下段ほど上にずれる)。割り切れていない (`adjusted` でも直らない) 場合は提案せず警告
- `grid` の `OUTPUT_SIZE` 提案 = 1 セル目の `W x H` (合成には使われず、カメラプレビューの縦横比だけ決まる)。セルの大きさが揃っていない (`uniform=no`) ときは、カメラの見た目と合成の切り抜きがセルごとに少し違う旨を警告

### 2. 自動化項目の決定

AskUserQuestion 1 回で以下をまとめて聞く (タブ形式):

| 項目 | 選択肢 |
|------|--------|
| printerType | 1-c の提案 (推奨) / 他の `MSPrinterType` |
| layout | 1-c / 1-d の提案 (推奨) / もう一方 |
| レイアウト値 | `strip`: 検出値 (推奨) / main 既定値 (555x1540 / 20 / 20) / Other (`WxH offsetY marginY`)。`grid`: `CELL:` (推奨) / `WINDOW:` 実測 (bleed なし) / Other (`x,y,w,h;…`) |
| outputSize | 1-e の提案 (推奨) / Other (`WxH`) |
| eventCode | `{EVENT_CODE}` が既知ならそれ / Other。形式 `^[0-9]{3,5}_[a-z0-9_]+$` を検証し、`_mirrorsnap` で終わらなければ警告 |
| 任意項目 (multiSelect) | 下表の「既定」が ON のものを先頭にして提示 |

**自動化項目チェックリスト** (この表が拡張ポイント。項目を増やすときは行を追加し、Step 6 に `#### 6-x` ブロックを追加する):

| ID | 既定 | 対象 | 内容 |
|----|------|------|------|
| `frames` | 必須 | `MSFourCut.swift` の `let fourCutFrameNames = [ … ]` | 要素をフレーム登録名 (拡張子なし) に置換。1 デザインなら 1 要素 (既定の 4 重複は作らない) |
| `thumbs` | 必須 | `MSFourCut.swift` の `let thumbFrameNames = [ … ]` | 要素をサムネイル登録名に置換 (無ければフレーム名) |
| `resultSize` | 必須 | `MSFourCut.swift` の `frame.resultSize = CGSize(width: 603, height: 1795)` | `RESULT_SIZE` に置換 |
| `outputSize` | 必須 | `MSFourCut.swift` の `frame.outputSize = CGSize(width: 1110, height: 740)` | `OUTPUT_SIZE` に置換 |
| `printer` | 必須 | `MSFourCut.swift` の `frame.printerType = .MSPrinterTypeMitsubishiCpD90D_KG_Half` | 決定した printerType に置換 |
| `layoutStrip` | layout=strip | `MSComposerFourCut.swift` の `drawableAreaSize = CGSize(width: 555, height: 1540)` / `offsetY = 20` / `marginY = 20`、窓型なら `var outputImage = translated.composited(over: frameImage)` | 定数を置換。窓型は重ね順を `frameImage.composited(over: translated)` に入れ替え |
| `layoutGrid` | layout=grid | `references/fourcut_cell_layout.patch` (`MSFrame.swift` / `MSComposerFourCut.swift`) + `MSFourCut.swift` に `frame.fourCutCellRects` / `frame.baseColor` を挿入 | セル矩形経路を追加して値を設定 |
| `thumbAspect` | 自動 | `references/fourcut_thumb_aspect.patch` (`MSCameraViewController.swift` のサムネイル枠) | 撮影画面左下のサムネイル枠を `resultSize` の比率で決める。resultSize が 603x1795 以外なら必ず適用 (main の枠は KG ハーフ比固定で、L 判などでは画像が潰れる) |
| `eventCode` | 必須 | `MSSettingManager.swift` の `return "000_testsnap"` | 決定した eventCode に置換 |
| `appModes` | ON | `MSSettingManager.swift` の `availableAppModes()` | 配列を `MSFourCut.self` だけにする |
| `print` | OFF | `MSSettingManager.swift` の `static let initialPrint = false` | `true` に。選ぶと `settingVersion` も自動で ON |
| `countdown` | OFF | `MSFourCut.swift` の `frame.countdownUnit = 0.8` / `frame.countdownTimes = 5` | ユーザー入力値に置換 |
| `decorationMode` | OFF | `MSSettingManager.swift` `reset()` 内 `userDefaults.set(false, forKey: MSSettingManager.kShowDecorationMode)` | `false` → `true`。選ぶと `settingVersion` も自動で ON |
| `settingVersion` | 自動 | `MSSettingManager.swift` の `static let initialSettingVarsion = N` | `reset()` の既定値 (`print` / `decorationMode`) を変えた場合のみ N+1 |

### 3. 確認

AskUserQuestion で以下を表示する:

- コピー先: `{fourCutFramesRoot}/{RESOURCE_SUBDIR}/` とフレーム / サムネイルの登録名一覧 (縮小する場合はその旨)
- printerType / layout とレイアウト値 / resultSize / outputSize / eventCode / 適用する任意項目
- 変更するファイル: PNG ×N、`project.pbxproj`、`MSFourCut.swift`、`MSComposerFourCut.swift` (strip で既定値のままなら変更なし)、`MSFrame.swift` (grid のみ)、`MSCameraViewController.swift` (resultSize が KG ハーフ以外のとき)、`MSSettingManager.swift`

選択肢: 「適用する」「内容を変更する」(Step 2 に戻る)「キャンセル」

### 4. 素材をコピー

```bash
mkdir -p "{fourCutFramesRoot}/{RESOURCE_SUBDIR}"
cp "{src}" "{fourCutFramesRoot}/{RESOURCE_SUBDIR}/{NEWNAME}"                              # 通常
sips -Z {maxOutputLongSide} "{src}" --out "{fourCutFramesRoot}/{RESOURCE_SUBDIR}/{NEWNAME}"  # 長辺が上限を超えるフレームのみ
```

元フォルダは変更しない。コピー後に `ls -la` と `sips -g pixelWidth -g pixelHeight` で確認し、縮小した場合は `RESULT_SIZE` を実測値に更新する。

### 5. project.pbxproj に登録

```bash
python3 ~/.claude/skills/ms-photo-frames/references/pbxproj_add_frames.py \
  --pbxproj MirrorSnap.xcodeproj/project.pbxproj \
  --parent-group-uuid "{fourCutGroupUuid}" --subdir "{RESOURCE_SUBDIR}" --date "{EVENT_DATE}" \
  --files {フレーム NEWNAME...} {サムネイル NEWNAME...} --dry-run

python3 ~/.claude/skills/ms-photo-frames/references/pbxproj_add_frames.py \
  --pbxproj MirrorSnap.xcodeproj/project.pbxproj \
  --parent-group-uuid "{fourCutGroupUuid}" --subdir "{RESOURCE_SUBDIR}" --date "{EVENT_DATE}" \
  --files {フレーム NEWNAME...} {サムネイル NEWNAME...} --apply --verify
```

- `RESULT:no-op` なら「登録済み」と表示して次へ
- `ERROR: ... already registered in another group` なら名前重複。Step 1 に戻って slug を変える
- 新しいグループは `Resources/Frames/FourCut/<Subdir>` (親グループ `FourCut` の `path = FourCut;` の下に `path = <Subdir>;`) として作られ、実ファイルは `MirrorSnap/Resources/Frames/FourCut/<Subdir>/x.png` に解決される

### 6. 自動化項目の適用

各項目について `#### 6-x {ID}` ヘッダーを出し、**対象ファイルを Read してから Edit ツールで完全一致置換**する。
アンカー文字列が見つからない (main 側で変わっている) 場合は推測で編集せず、該当箇所を表示して AskUserQuestion で指示を仰ぐ。
Edit は必要な行だけに限定し、無関係な空白差分を出さない。

#### 6-1 frames / 6-2 thumbs (`MSFourCut.swift`)

`let fourCutFrameNames = [` から `]` までと `let thumbFrameNames = [` から `]` までを読み、要素行だけを置換する。インデント (半角スペース 12 個) と各行末のカンマを維持する:

```swift
        let fourCutFrameNames = [
            "frame_4cut_alcon_01",
        ]
        
        let thumbFrameNames = [
            "thumb_4cut_alcon_01",
        ]
```

#### 6-3 resultSize / 6-4 outputSize / 6-5 printer (`MSFourCut.swift`)

- `frame.resultSize = CGSize(width: 603, height: 1795)` → `frame.resultSize = CGSize(width: {W}, height: {H})`
- `frame.outputSize = CGSize(width: 1110, height: 740)` → `frame.outputSize = CGSize(width: {W}, height: {H})`
- `frame.printerType = .MSPrinterTypeMitsubishiCpD90D_KG_Half` → `frame.printerType = .{PRINTER}`

#### 6-6 layoutStrip (`MSComposerFourCut.swift`)

`if self.frame.printerType == .MSPrinterTypeMitsubishiCpD90D_KG_Half {` ブロック内の 3 行を置換:
`drawableAreaSize = CGSize(width: 555, height: 1540)` / `offsetY = 20` / `marginY = 20` → 決定値。
窓型のときはさらに `var outputImage = translated.composited(over: frameImage).cropped(to: CGRect(x: 0,` の
`translated.composited(over: frameImage)` を `frameImage.composited(over: translated)` に置換する (この行は 1 箇所)。
printerType を KG_Half 以外にした場合は strip 経路が使えない (0 除算) ので、`layoutGrid` に切り替えるか確認する。

#### 6-7 layoutGrid (`MSFrame.swift` / `MSComposerFourCut.swift` / `MSFourCut.swift`)

1. パッチ適用:
   ```bash
   git apply --check --whitespace=nowarn ~/.claude/skills/ms-fourcut-frames/references/fourcut_cell_layout.patch && \
   git apply --whitespace=nowarn ~/.claude/skills/ms-fourcut-frames/references/fourcut_cell_layout.patch
   ```
   (`--whitespace=nowarn` はリポジトリの空行が行末空白付きで、パッチもそれに合わせているため)
   `--check` が失敗したら (main 側の `MSFrame.swift` / `MSComposerFourCut.swift` が変わっている) `--reject` や `-3` は使わず、パッチの内容 (`cat`) と失敗した hunk を表示して AskUserQuestion で指示を仰ぐ。既に適用済み (`git apply --check --reverse` が通る) なら「適用済み」と表示して次へ
2. `MSFourCut.swift` の `frame.resultSize = CGSize(width: {W}, height: {H})` 行の**直後**に、同じインデントで挿入 (`WINDOW:` / `CELL:` の値は左上原点のまま):
   ```swift
            // 4 コマの配置矩形 (resultSize と同じ座標系, 左上原点)。透過窓を detect_windows.swift で実測した値
            frame.fourCutCellRects = [
                CGRect(x: 38, y: 38, width: 448, height: 604),
                CGRect(x: 522, y: 38, width: 448, height: 604),
                CGRect(x: 38, y: 678, width: 448, height: 604),
                CGRect(x: 522, y: 678, width: 448, height: 604),
            ]
            // 素材の地色 (外周を実測)。写真やフレームで覆われない領域が黒くならないようにする
            frame.baseColor = UIColor(red: 30.0 / 255.0, green: 144.0 / 255.0, blue: 255.0 / 255.0, alpha: 1.0)
   ```
   フレームごとに地色が違う場合は `for (i, frameName) in fourCutFrameNames.enumerated()` の前に `let baseColors = [ UIColor(...), ... ]` を置き、`frame.baseColor = baseColors[i]` にする (BABYMONSTER 案件と同じ書式)

#### 6-7b thumbAspect (`MSCameraViewController.swift`)

resultSize が 603x1795 (KG ハーフ) 以外のとき:
```bash
git apply --check --whitespace=nowarn ~/.claude/skills/ms-fourcut-frames/references/fourcut_thumb_aspect.patch && \
git apply --whitespace=nowarn ~/.claude/skills/ms-fourcut-frames/references/fourcut_thumb_aspect.patch
```
`thumbImageView` の枠 (`w * 0.111 x h * 0.245`、KG ハーフ比固定) を `session.frame.resultSize` の比率から計算した大きさ (幅の上限は従来どおり `w * 0.111`。L 判なら iPad で約 114x163pt になり撮影プレビューに重ならない) に変え、左下に寄せたまま `contentMode = .scaleAspectFit` にする。当たらなければ 6-7 と同様に質問する。

#### 6-8 eventCode (`MSSettingManager.swift`)

`return "000_testsnap"` → `return "{EVENT_CODE}"` (`var eventCode: String` の getter 内の 1 箇所のみ)

#### 6-9 appModes (`MSSettingManager.swift`)

`availableAppModes()` の `return [` 〜 `]` の中を `MSFourCut.self,` の 1 行にする (他の `MSXxx.self,` 行と空行を削除)。

#### 6-10 print (`MSSettingManager.swift`)

`static let initialPrint = false` → `static let initialPrint = true`

#### 6-11 countdown (`MSFourCut.swift`)

`frame.countdownUnit = 0.8` / `frame.countdownTimes = 5` をそれぞれ置換。

#### 6-12 decorationMode (`MSSettingManager.swift`)

`reset()` 内の `userDefaults.set(false, forKey: MSSettingManager.kShowDecorationMode)` → `true`。

#### 6-13 settingVersion (`MSSettingManager.swift`)

`static let initialSettingVarsion = {N}` → `{N+1}`。6-10 / 6-12 を適用した場合は必ず行う (`reset()` は `initialSettingVarsion` が保存値と違うときしか走らない)。

### 7. 検証

```bash
bash ~/.claude/skills/ms-photo-frames/references/pbxproj_verify.sh {NEWNAME...}
git status --short
git diff --stat
```

- `PARSE:NG` なら pbxproj が壊れている。`git diff MirrorSnap.xcodeproj/project.pbxproj` を表示し、`git checkout -- MirrorSnap.xcodeproj/project.pbxproj` で戻すか確認する
- `REALPATH:` の `missing` が 0、`NAME:...|REGISTERED:yes|EXISTS:yes` が全ファイル分あること
- `git diff --stat` の対象が PNG + `project.pbxproj` + `MSFourCut.swift` + (`MSComposerFourCut.swift`) + (grid: `MSFrame.swift`) + (thumbAspect: `MSCameraViewController.swift`) + (`MSSettingManager.swift`) だけであること
- grid のときは `grep -n "fourCutCellRects" MirrorSnap/MSFrame.swift MirrorSnap/Composer/MSComposerFourCut.swift MirrorSnap/Utilities/Helper/Normal/MSFourCut.swift` で 3 ファイルに揃って入っていること

### 8. コミット確認

`--no-commit` の場合: 「コミットは親スキルがプレビュー確認後に行う」と表示して終了する。

それ以外: 変更を 2 コミットに分けて提案する (1 機能 1 コミット。タイトルは英語、本文は日本語可、`Co-Authored-By` は付けない):

1. `Add: {RESOURCE_SUBDIR} four cut frames`
   - 対象: `{fourCutFramesRoot}/{RESOURCE_SUBDIR}/*.png`、`MirrorSnap.xcodeproj/project.pbxproj`、`MirrorSnap/Utilities/Helper/Normal/MSFourCut.swift`、`MirrorSnap/Composer/MSComposerFourCut.swift`、(grid) `MirrorSnap/MSFrame.swift`、(thumbAspect) `MirrorSnap/UI/Camera/MSCameraViewController.swift`
   - 本文例 (strip): `{RESOURCE_SUBDIR} 案件向けの 4cut フレーム N 枚 (WxH, KG ハーフ) を追加し、描画領域を WxH / offsetY N / marginY N に変更する`
   - 本文例 (grid): `{RESOURCE_SUBDIR} 案件向けの 4cut フレーム N 枚 (WxH, L 判 2x2) を追加する。セル矩形レイアウト経路 (fourCutCellRects / baseColor) は BABYMONSTER ブランチ 3da6295a 由来で、この案件ブランチ限定の変更`
2. `Update: Event settings for {RESOURCE_SUBDIR}`
   - 対象: `MirrorSnap/MSSettingManager.swift`
   - 本文例: `eventCode を {EVENT_CODE} に設定し、利用可能モードを 4Cut のみにする`

AskUserQuestion「コミットする」/「後で」/「キャンセル」。「コミットする」の場合のみ:

```bash
git add "{fourCutFramesRoot}/{RESOURCE_SUBDIR}" MirrorSnap.xcodeproj/project.pbxproj \
  MirrorSnap/Utilities/Helper/Normal/MSFourCut.swift MirrorSnap/Composer/MSComposerFourCut.swift MirrorSnap/MSFrame.swift \
  MirrorSnap/UI/Camera/MSCameraViewController.swift
git commit -m "Add: {RESOURCE_SUBDIR} four cut frames" -m "{本文}"
git add MirrorSnap/MSSettingManager.swift
git commit -m "Update: Event settings for {RESOURCE_SUBDIR}" -m "{本文}"
```

`git add` は明示パスのみ (`-A` や `.` は使わない)。変更していないファイルを `git add` しても害はない。

## Technical Notes

- **2 種類のレイアウト経路**: `strip` は main の `MSComposerFourCut.compose` (各カットを `outputSize` に aspect fill → `min(drawableW/outW, cellH/outH)` で縮小 → 描画領域の上から順に配置 → 水平中央、上端は画像上端から `offsetY`)。`grid` は `fourcut_cell_layout.patch` の `composeWithCellRects` (下地色 → 各カットを cellRect に aspect fill → 左上原点を左下原点へ変換して配置 → フレームを上に重ねる)。パッチは BABYMONSTER ブランチ `3da6295a` から空白差分を除いて main のコンテキストに合わせたもので、**main には取り込まない** (案件ブランチ限定、ユーザー方針)
- **重ね順と bleed**: 透過窓型のフレームでは窓の内側に食い込む装飾を隠さないようフレームを写真の上に重ねる (UMAJO 案件 c344213a)。そのとき窓の縁に 1px の隙間が出ないよう写真を窓より `fourCutBleed` px 大きくする。背景型 (透過なし) で写真を上に重ねる場合は bleed 不要
- **outputSize の比**: strip 経路は `scale = min(scaleX, scaleY)` で縮小し、配置の y に `scaled.extent.size.height` (実高) を使う。outputSize の比がセルの比とずれると縮んだ分だけ下段ほど上にずれるので、提案値は丸めない
- **resultSize = PNG 実寸**: 合成の最後に `frameImage.composited(over:)` / `.cropped(to: resultRect)` するだけでフレームは拡大縮小されない。素材が大きい場合は PNG 自体を縮小して登録する (BABYMONSTER は 2016x2880 → 1434x2048)
- **サムネイル枠 (thumbAspect)**: 撮影画面左下の `thumbImageView` は main では KG ハーフ比の固定枠 + 引き伸ばし表示なので、L 判などでは潰れて見える (Alcon 案件で発覚)。`fourcut_thumb_aspect.patch` で resultSize の比率に合わせる。BABYMONSTER ブランチは `contentMode = .scaleAspectFit` の 1 行だけだったが、縦長の箱の中で小さく浮くため枠の計算も変える
- **printerType**: 4cut の印刷は `captureCount != 0` なので合成済み画像を 2 倍するだけ (`MSImageUtil.swift:43-44`) で、printerType は用紙の指定にしか効かない。ただし strip 経路は `KG_Half` のときしか定数が入らず、それ以外は 0 除算になる
- **触らないもの**: `frame.frameNames = ["frame_clear"]` (撮影プレビュー用の透明フレーム。コマ別プレビューは対象外)、既存の `frame_4cut_01/02` と `4Cut_thumb_*` (過去のブランチも追加のみで運用)、`MSFourCutMovie` / `MSFourCutDepth`
- **pbxproj / ID 形式 / xcodeproj gem を書き込みに使わない理由**: `ms-photo-frames/SKILL.md` の Technical Notes と同じ
- **initialSettingVarsion**: 変えると次回起動時に `reset()` が走り既存端末の設定が全て初期化される。`reset()` の既定値を変えた時だけ上げる
