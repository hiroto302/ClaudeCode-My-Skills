---
name: ms-photo-frames
description: MirrorSnap の Photo Mode (通常撮影 / MSPhoto) のフレーム PNG を差し替え、project.pbxproj への登録・MSPhoto.swift の frameNames / outputSize・eventCode 等のイベント設定をまとめて適用する。「/ms-photo-frames」「フレームを差し替えて」と言った時にトリガーする。
allowed-tools: Bash, Read, Edit, AskUserQuestion
---

# ms-photo-frames

Photo Mode (`MSPhoto`) 用の新しいフレーム PNG をリポジトリに取り込み、必要なコード変更を適用するスキル。
`ms-photo-event` (親) の Step 3 として呼ばれるほか、単独でも実行できる。

PNG を置くだけでは使えない点に注意:
- フレームは `MSPhoto.createFrames()` の**ハードコード配列** (`MirrorSnap/Utilities/Helper/Normal/MSPhoto.swift`) で決まる
- PNG は `Bundle.main.path(forResource:ofType:"png")!` で名前解決される。`project.pbxproj` に未登録だと**実行時にクラッシュ**し、名前はバンドル内で一意でなければならない
- `outputSize` (合成結果のピクセルサイズ) はフレームの縦横比と一致させる必要がある (写真は aspect fill、フレームは aspect fit で重ねるため)

## Trigger

ユーザーが `/ms-photo-frames <素材フォルダ> [--event-code <code>] [--subdir <Name>] [--no-commit]` と入力した時、または「フレームを差し替えて」等と依頼された時に実行する。

## Configuration

`~/.claude/skills/ms-photo-event/config.json` (共通。無ければ既定値):

| キー | デフォルト | 説明 |
|------|-----------|------|
| `framesRoot` | `MirrorSnap/Resources/Frames` | 素材のコピー先の親ディレクトリ |
| `maxOutputLongSide` | `2048` | outputSize 提案時の長辺上限 |

## 引数と状態

| 名前 | 親から渡される場合 | 単独実行時の決め方 |
|------|-------------------|-------------------|
| `FRAME_SRC_DIR` | 渡される | 第 1 引数。無ければ AskUserQuestion (Other でパス入力) |
| `EVENT_BRANCH` / `DEV_BRANCH` | 渡される | `git rev-parse --abbrev-ref HEAD`。`dev/` で始まらなければ AskUserQuestion「このブランチで続行」/「中止」 |
| `EVENT_DATE` | 渡される | `EVENT_BRANCH` の先頭 6 桁。取れなければ `date +%y%m%d` |
| `EVENT_CODE` | 渡される | `--event-code`、無ければ Step 2 で質問 |
| `RESOURCE_SUBDIR` | 渡される | `--subdir`、無ければ EVENT_NAME (ブランチ名の日付以降) から英数字以外を除き先頭を大文字に (例: `261104_athletia` → `Athletia`) |
| `NO_COMMIT` | 親は常に `--no-commit` | `--no-commit` 指定時 true |

終了時に `FRAME_NAMES[]` / `OUTPUT_SIZE` / `RESOURCE_SUBDIR` / `EVENT_CODE` / 変更ファイル一覧を表で出力する。

## 進捗表示ルール

各ステップで **必ず** `### Step {番号}: {ステップ名}` 形式のヘッダーと結果サマリーを表示すること。

| Step | ヘッダー | 表示内容 |
|------|---------|---------|
| 0 | `### Step 0: 設定読み込みとブランチ確認` | 現在のブランチ、EVENT_BRANCH、framesRoot |
| 1 | `### Step 1: 素材 PNG の検査` | ファイルごとの表 (名前 / WxH / alpha / 比率 / 重複 / 判定 / 登録名) と outputSize 提案 |
| 2 | `### Step 2: 自動化項目の決定` | AskUserQuestion (eventCode / outputSize / 任意項目) |
| 3 | `### Step 3: 確認` | AskUserQuestion (適用する / 内容を変更する / キャンセル) |
| 4 | `### Step 4: 素材をコピー` | コピー先と登録名 |
| 5 | `### Step 5: project.pbxproj に登録` | dry-run の挿入計画 → 適用行数 → verify 結果 |
| 6 | `### Step 6: 自動化項目の適用` | 項目ごとに `#### 6-x {項目}` で Edit 内容 |
| 7 | `### Step 7: 検証` | pbxproj パース結果、`git diff --stat` |
| 8 | `### Step 8: コミット確認` | diff 要約 + コミットメッセージ案、AskUserQuestion。`--no-commit` 時は「親スキルがプレビュー後にコミットする」と表示してスキップ |

## Workflow

### 0. 設定読み込みとブランチ確認

config.json を読む。`git rev-parse --abbrev-ref HEAD` で現在のブランチを確認し、
`dev/` で始まらなければ AskUserQuestion で続行可否を聞く (`main` 上なら**続行させない**)。

### 1. 素材 PNG の検査

```bash
bash ~/.claude/skills/ms-photo-frames/references/inspect_frames.sh "{FRAME_SRC_DIR}" \
  --slug "{EVENT_NAME}" --max-long-side {maxOutputLongSide}
```

出力 (1 ファイル 1 行の `KEY:value|...` と末尾の `SUMMARY:`) を表にして表示する。

| 判定 | 対応 |
|------|------|
| `VALID:unreadable` | そのファイルを除外し警告 |
| `VALID:duplicate-name` | 同名が pbxproj / Resources に既にある。NEWNAME を `frame_<slug>_NN` に変えて続行するか確認 |
| `WARN:no-alpha` | 透過がないので写真が完全に隠れる。意図的 (背景として使う等) か確認。既定は除外 |
| `NEWNAME` が元と違う | 名前を正規化した旨を表示。**一部だけ正規化された場合は全ファイルを `frame_<slug>_NN` に揃えることを提案**する |
| `uniform_ratio=no` | 縦横比の違うフレームが混在。outputSize はモードに 1 つしか持てないため**中止**し、素材の整理を依頼する |

`proposed_output` を outputSize の提案値として Step 2 に渡す。

### 2. 自動化項目の決定

AskUserQuestion 1 回で以下をまとめて聞く (タブ形式):

| 項目 | 選択肢 |
|------|--------|
| eventCode | `{EVENT_CODE}` が既知ならそれ / Other で入力。形式 `^[0-9]{3,5}_[a-z0-9_]+$` を検証し、`_mirrorsnap` で終わらなければ警告 (例: `20702_athletia_mirrorsnap`) |
| outputSize | 提案値 (推奨) / 素材実寸 / Other (`WxH`) |
| 任意項目 (multiSelect) | 下表の「既定」が ON のものを先頭にして提示 |

**自動化項目チェックリスト** (この表が拡張ポイント。項目を増やすときは行を追加し、Step 6 に `#### 6-x` ブロックを追加する):

| ID | 既定 | 対象 | 内容 |
|----|------|------|------|
| `frames` | 必須 | `MSPhoto.swift` の `let frameNames = [ … ]` | 要素を新しい登録名 (拡張子なし) に置換 |
| `outputSize` | 必須 | `MSPhoto.swift` の `frame.outputSize = CGSize(width: 2000, height: 2000)` | 決定した WxH に置換 |
| `eventCode` | 必須 | `MSSettingManager.swift` の `return "000_testsnap"` | 決定した eventCode に置換 |
| `appModes` | ON | `MSSettingManager.swift` の `availableAppModes()` | 配列を `MSPhoto.self` だけにする (他モードの行を削除) |
| `countdown` | OFF | `MSPhoto.swift` の `frame.countdownUnit = 0.8` / `frame.countdownTimes = 5` | ユーザー入力値に置換 (例: `5.0 / 3.0` と `3`) |
| `decorationMode` | OFF | `MSSettingManager.swift` `reset()` 内 `userDefaults.set(false, forKey: MSSettingManager.kShowDecorationMode)` | `false` → `true`。選ぶと `settingVersion` も自動で ON |
| `settingVersion` | 自動 | `MSSettingManager.swift` の `static let initialSettingVarsion = N` | `reset()` の既定値を変えた場合のみ N+1 に (既存端末の設定を初期化させるため) |

### 3. 確認

AskUserQuestion で以下を表示する:

- コピー先: `{framesRoot}/{RESOURCE_SUBDIR}/` と登録名一覧
- outputSize / eventCode / 適用する任意項目
- 変更するファイル: PNG ×N、`project.pbxproj`、`MSPhoto.swift`、`MSSettingManager.swift`

選択肢: 「適用する」「内容を変更する」(Step 2 に戻る)「キャンセル」

### 4. 素材をコピー

```bash
mkdir -p "{framesRoot}/{RESOURCE_SUBDIR}"
cp "{FRAME_SRC_DIR}/{元ファイル名}" "{framesRoot}/{RESOURCE_SUBDIR}/{NEWNAME}"   # ファイルごと
```

元フォルダは変更しない。コピー後に `ls -la` で確認する。

### 5. project.pbxproj に登録

まず dry-run で挿入計画を表示し、次に適用 + 検証する:

```bash
python3 ~/.claude/skills/ms-photo-frames/references/pbxproj_add_frames.py \
  --pbxproj MirrorSnap.xcodeproj/project.pbxproj \
  --subdir "{RESOURCE_SUBDIR}" --date "{EVENT_DATE}" \
  --files {NEWNAME...} --dry-run

python3 ~/.claude/skills/ms-photo-frames/references/pbxproj_add_frames.py \
  --pbxproj MirrorSnap.xcodeproj/project.pbxproj \
  --subdir "{RESOURCE_SUBDIR}" --date "{EVENT_DATE}" \
  --files {NEWNAME...} --apply --verify
```

- `RESULT:no-op` なら「登録済み」と表示して次へ (再実行しても安全)
- `ERROR: ... already registered in another group` なら名前重複。Step 1 に戻って登録名を変える
- 親グループは既定で `Resources/Frames` (`FBE5A0142A2D739A00E0A9D5`)。`framesRoot` を変えた場合は `--parent-group-uuid` で対応するグループ UUID を渡す

### 6. 自動化項目の適用

各項目について `#### 6-x {ID}` ヘッダーを出し、**対象ファイルを Read してから Edit ツールで完全一致置換**する。
アンカー文字列が見つからない (main 側で変わっている) 場合は推測で編集せず、該当箇所を表示して AskUserQuestion で指示を仰ぐ。
エディタの自動整形で無関係な空白差分が出ないよう、Edit は必要な行だけに限定する。

#### 6-1 frames (`MSPhoto.swift`)

`let frameNames = [` から `]` までのブロックを読み、要素行だけを置換する。インデント (半角スペース 28 個) と各行末のカンマを維持する:

```swift
        let frameNames = [
                            "frame_athletia_01",
                            "frame_athletia_02",
        ]
```

#### 6-2 outputSize (`MSPhoto.swift`)

`frame.outputSize = CGSize(width: 2000, height: 2000)` → `frame.outputSize = CGSize(width: {W}, height: {H})`

#### 6-3 eventCode (`MSSettingManager.swift`)

`return "000_testsnap"` → `return "{EVENT_CODE}"` (`var eventCode: String` の getter 内の 1 箇所のみ)

#### 6-4 appModes (`MSSettingManager.swift`)

`availableAppModes()` の `return [` 〜 `]` の中を `MSPhoto.self,` の 1 行にする (他の `MSXxx.self,` 行と空行を削除)。

#### 6-5 countdown (`MSPhoto.swift`)

`frame.countdownUnit = 0.8` / `frame.countdownTimes = 5` をそれぞれ置換。

#### 6-6 decorationMode (`MSSettingManager.swift`)

`reset()` 内の `userDefaults.set(false, forKey: MSSettingManager.kShowDecorationMode)` → `true`。

#### 6-7 settingVersion (`MSSettingManager.swift`)

`static let initialSettingVarsion = {N}` → `{N+1}`。6-6 を適用した場合は必ず行う。

### 7. 検証

```bash
bash ~/.claude/skills/ms-photo-frames/references/pbxproj_verify.sh {NEWNAME...}
git status --short
git diff --stat
```

- `PARSE:NG` なら pbxproj が壊れている。`git diff MirrorSnap.xcodeproj/project.pbxproj` を表示し、`git checkout -- MirrorSnap.xcodeproj/project.pbxproj` で戻すか確認する
- `REALPATH:` で `missing` が 0 であること。`NAME:...|REGISTERED:yes|EXISTS:yes` が全ファイル分あること
- `git diff --stat` で意図しないファイルが変わっていないこと

### 8. コミット確認

`--no-commit` の場合: 「コミットは親スキルがプレビュー確認後に行う」と表示して終了する。

それ以外: 変更を 2 コミットに分けて提案する (1 機能 1 コミット。タイトルは英語、本文は日本語可、`Co-Authored-By` は付けない):

1. `Add: {RESOURCE_SUBDIR} photo mode frames`
   - 対象: `{framesRoot}/{RESOURCE_SUBDIR}/*.png`、`MirrorSnap.xcodeproj/project.pbxproj`、`MirrorSnap/Utilities/Helper/Normal/MSPhoto.swift`
   - 本文例: `{RESOURCE_SUBDIR} 案件向けのフレーム N 枚 (WxH) を追加し、outputSize を WxH に変更する`
2. `Update: Event settings for {RESOURCE_SUBDIR}`
   - 対象: `MirrorSnap/MSSettingManager.swift`
   - 本文例: `eventCode を {EVENT_CODE} に設定し、利用可能モードを通常撮影のみにする`

AskUserQuestion「コミットする」/「後で」/「キャンセル」。「コミットする」の場合のみ:

```bash
git add "{framesRoot}/{RESOURCE_SUBDIR}" MirrorSnap.xcodeproj/project.pbxproj MirrorSnap/Utilities/Helper/Normal/MSPhoto.swift
git commit -m "Add: {RESOURCE_SUBDIR} photo mode frames" -m "{本文}"
git add MirrorSnap/MSSettingManager.swift
git commit -m "Update: Event settings for {RESOURCE_SUBDIR}" -m "{本文}"
```

`git add` は明示パスのみ (`-A` や `.` は使わない)。

## Technical Notes

- **pbxproj の 4 箇所**: PNG 1 枚につき `PBXBuildFile` / `PBXFileReference` / 所属 `PBXGroup` の children / ターゲットの `PBXResourcesBuildPhase` の files。`pbxproj_add_frames.py` は過去コミット (`3decc12e` BABYMONSTER 等) と同じ最小 diff で挿入する
- **ID 形式**: `{YYMMDD}{KIND}{NN}000000000000{SALT}` の 24 桁 16 進 (KIND: `F1`=FileReference, `B1`=BuildFile, `D1`=Group)。過去の手作り ID `260922B101000000000000AA` に倣う。衝突すれば SALT を `AB`, `AC` と繰り上げる
- **xcodeproj gem を書き込みに使わない理由**: `Xcodeproj::Project.open` → `save` の往復だけで約 50 行の無関係な diff (packageReferences の消失、フェーズの並び替え) が出る。読み取り検証 (`pbxproj_verify.sh`) にのみ使う
- **outputSize の前例**: 正方形素材 → `2000x2000` (既定) / 1008x1440 素材 → 実寸 (Athletia) / 1920x2560 素材 → `1536x2048` (BABYMONSTER、長辺 2048 で比率維持)
- **eventCode の形式**: `<5 桁 ID>_<name>_mirrorsnap` (例: `20697_vuefes_mirrorsnap`)。アップロード先 (`MSMediaUploader`)、印刷ログ、Sentry タグ、設定画面に使われる。`App.swift` にも同名の `eventCode` があるが呼び出し元が無いため変更しない
- **initialSettingVarsion**: 変えると次回起動時に `reset()` が走り**既存端末の設定が全て初期化**される。`reset()` の既定値を変えた時だけ上げる
- **既存フレーム `frame_snsnap_*` は削除しない**: 過去のイベントブランチも追加のみで運用している
