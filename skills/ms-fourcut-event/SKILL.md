---
name: ms-fourcut-event
description: MirrorSnap の 4cut Mode (MSFourCut、4 カット撮影) で新しいイベント案件を立ち上げる一連の流れを自動化する親スキル。main 最新化 → イベントブランチと dev ブランチ作成 → フレーム / サムネイル差し替えとレイアウト設定 (KG ハーフ縦 1 列 / L 判 2x2 の判別と透過窓の自動検出) → 合成プレビュー確認 → コミット → IPA 書き出し (xcode-adhoc-export) → イベントブランチへ PR マージ (ms-event-merge)。「/ms-fourcut-event」「新しいイベントの 4cut を準備して」と言った時にトリガーする。
allowed-tools: Bash, Read, Edit, Write, AskUserQuestion
---

# ms-fourcut-event

MirrorSnap で新しい案件 (イベント) の 4cut Mode ビルドを作るまでの一連の作業を、
サブスキルを順に呼び出して進める親スキル。Photo Mode 用の `ms-photo-event` と同じ構成で、
Step 3 / 4 だけが 4cut 専用のサブスキルに置き換わる。各サブスキルは単独でも実行できる。

| 工程 | サブスキル | 内容 |
|------|-----------|------|
| 1〜3 | `ms-event-branch` | main を最新化し、`<YYMMDD>_<event>` と `dev/<YYMMDD>_<event>` を作る |
| 4 | `ms-fourcut-frames` | フレーム / サムネイル PNG のコピー、pbxproj 登録、`MSFourCut.swift` / `MSComposerFourCut.swift` (/ `MSFrame.swift`) / `MSSettingManager.swift` の編集 |
| 5 | `ms-fourcut-preview` | 番号付きサンプル 4 枚をフレームに合成してプレビュー |
| 5' | (ms-fourcut-frames Step 8) | プレビュー OK 後にコミット |
| 6 | `xcode-adhoc-export` | Archive → Ad Hoc IPA 書き出し (→ `mirrorsnap-upload` で配布サイトへ) |
| 7 | `ms-event-merge` | `dev/<event>` → `<event>` の PR 作成とマージ |

## Trigger

ユーザーが `/ms-fourcut-event [YYMMDD] <eventname> [素材フォルダ]` と入力した時、または「新しいイベントの 4cut を準備して」等と依頼された時に実行する。

## Configuration

`~/.claude/skills/ms-photo-event/config.json` (スキル家族で共通。**Git 管理外**、雛形は `ms-photo-event/config.example.json`):

| キー | デフォルト | 説明 |
|------|-----------|------|
| `remote` | `origin` | リモート名 |
| `baseBranch` | `main` | イベントブランチの派生元 |
| `devBranchPrefix` | `dev/` | 開発ブランチの接頭辞 |
| `fourCutFramesRoot` | `MirrorSnap/Resources/Frames/FourCut` | 素材のコピー先の親 |
| `fourCutGroupUuid` | `FBB139622D915ABC0014748C` | 上記に対応する pbxproj グループ |
| `fourCutBleed` | `2` | 写真を窓より何 px 大きくするか |
| `previewBaseDir` | `/tmp/ms-frame-preview` | プレビュー出力先 |
| `maxOutputLongSide` | `2048` | フレーム PNG の長辺上限 (超えると縮小して登録) |

config.json が無ければ Step 0 で `config.example.json` と同じ内容を Write ツールで作成する (値の確認は不要、既定のまま作る)。
既存の config.json に 4cut 用キーが無ければ既定値で補う (ファイルに追記する)。

## 状態の受け渡し

サブスキル間の状態は会話コンテキストで渡す。**各ステップの終わりに必ず次の表を更新して表示する**:

| 変数 | 値 |
|------|-----|
| EVENT_DATE / EVENT_NAME | |
| EVENT_BRANCH / DEV_BRANCH | |
| EVENT_CODE | |
| FRAME_SRC_DIR / RESOURCE_SUBDIR | |
| FRAME_NAMES / THUMB_NAMES | |
| RESULT_SIZE / OUTPUT_SIZE / PRINTER | |
| LAYOUT (strip: drawable / offsetY / marginY / order、grid: cells / baseColor) | |
| PREVIEW_DIR | |
| IPA_PATH / 配布 URL | |
| PR_URL | |

サブスキルを呼ぶときの規則: **`~/.claude/skills/<サブスキル>/SKILL.md` を Read し、そのワークフローを実行する。既に確定している状態は再質問せずに使う。** サブスキルの進捗ヘッダー (`### Step N:`) はそのまま表示してよいが、親のどの工程かが分かるよう親のヘッダーを先に出す。

## 進捗表示ルール

各ステップで **必ず** `### Step {番号}: {ステップ名}` 形式のヘッダーと結果サマリーを表示すること。

| Step | ヘッダー | 表示内容 |
|------|---------|---------|
| 0 | `### Step 0: 設定と前提チェック` | リポジトリ検出、`gh auth status`、python3 / swift / sips の有無、config.json |
| 1 | `### Step 1: イベント情報の入力` | AskUserQuestion の結果と状態表 |
| 2 | `### Step 2: ブランチ作成 (ms-event-branch)` | サブスキルの結果 |
| 3 | `### Step 3: フレーム差し替え (ms-fourcut-frames)` | サブスキルの結果 (`--no-commit`) |
| 4 | `### Step 4: プレビュー (ms-fourcut-preview)` | サブスキルの結果と判定 |
| 5 | `### Step 5: コミット` | ms-fourcut-frames Step 8 の結果 |
| 6 | `### Step 6: IPA 書き出し (xcode-adhoc-export)` | IPA パス、(アップロードした場合) 配布 URL |
| 7 | `### Step 7: マージ (ms-event-merge)` | PR URL、マージ結果 |
| 8 | `### Step 8: 完了報告` | 最終の状態表 |

## Workflow

### 0. 設定と前提チェック

```bash
git rev-parse --show-toplevel && ls *.xcworkspace
gh auth status
which python3 swift sips
```

- `.xcworkspace` が無ければ MirrorSnap のリポジトリで実行するよう案内して終了
- `gh` 未認証なら `gh auth login` を案内して終了 (Step 7 で必要)
- config.json が無ければ作成する。4cut 用キーが無ければ補う

### 1. イベント情報の入力

引数で足りないものを AskUserQuestion 1 回 (タブ形式) で聞く:

| 項目 | 選択肢 |
|------|--------|
| イベント開始日 (YYMMDD) | 今日 (`date +%y%m%d`) / Other で入力 |
| イベント名 | Other で入力 (英数字、例: `alcon`) |
| eventCode | Other で入力 (例: `20710_alcon_mirrorsnap`)。「後で決める」も可 (その場合 Step 3 で聞く) |
| 素材フォルダ | Other でパス入力 (Finder からドラッグしたパスで可)。フレームとサムネイル (`thumb` を名前に含む、または `thumb/` サブフォルダ) を含める |

入力後に状態表を表示する。

### 2. ブランチ作成 (ms-event-branch)

`~/.claude/skills/ms-event-branch/SKILL.md` を Read して実行する。EVENT_DATE / EVENT_NAME は渡す。
サブスキル内の確認 (stale な `dev` ブランチの削除、ブランチ作成 + push) はそのまま行う。
キャンセルされたらここで終了する (状態表を表示)。

### 3. フレーム差し替え (ms-fourcut-frames)

`~/.claude/skills/ms-fourcut-frames/SKILL.md` を Read し、**`--no-commit` 相当**で実行する
(コミットはプレビュー確認後の Step 5 で行う)。FRAME_SRC_DIR / EVENT_CODE / EVENT_BRANCH を渡す。
終了時の FRAME_NAMES / THUMB_NAMES / RESULT_SIZE / OUTPUT_SIZE / PRINTER / LAYOUT を状態表に記録する。

### 4. プレビュー (ms-fourcut-preview)

`~/.claude/skills/ms-fourcut-preview/SKILL.md` を Read して実行する。FRAME_NAMES / RESULT_SIZE / OUTPUT_SIZE / LAYOUT / PREVIEW_DIR を渡す。

判定が「レイアウト値を直す」の場合: 確定した値で ms-fourcut-frames の Step 6 (`layoutStrip` または `layoutGrid` の `MSFourCut.swift` 挿入部分) を再適用し、Step 4 を再実行する。

判定が「素材を差し替える」の場合:
1. AskUserQuestion で新しい素材フォルダを聞く
2. Step 3 の変更を戻すことを確認した上で:
   ```bash
   git checkout -- MirrorSnap.xcodeproj/project.pbxproj MirrorSnap/MSFrame.swift \
     MirrorSnap/Utilities/Helper/Normal/MSFourCut.swift MirrorSnap/Composer/MSComposerFourCut.swift \
     MirrorSnap/UI/Camera/MSCameraViewController.swift MirrorSnap/MSSettingManager.swift
   rm -rf "{fourCutFramesRoot}/{RESOURCE_SUBDIR}"
   ```
3. Step 3 からやり直す

判定が「中止」の場合: 変更は戻さずに状態表を表示して終了する (ユーザーが手で調整できるように)。

### 5. コミット

ms-fourcut-frames の Step 8 (コミット確認) を実行する。「後で」が選ばれたら、以降の工程 (書き出し / マージ) は
未コミットのまま進められないことを伝え、状態表を表示して終了する。

### 6. IPA 書き出し (xcode-adhoc-export)

AskUserQuestion「IPA を書き出す」/「スキップして Step 7 へ」/「ここで終了」。

書き出す場合: `~/.claude/skills/xcode-adhoc-export/SKILL.md` を Read して実行する。
- Git Branch は `DEV_BRANCH` として検出されるので、エクスポートパスにもそれが使われる (問題ない)
- その Step 10 から `mirrorsnap-upload` に進む場合、**title にはカレントブランチ名 (`dev/...`) ではなく `EVENT_BRANCH` を使う**よう明示して渡す
- IPA パスと配布サイトの管理画面 URL を状態表に記録する

### 7. マージ (ms-event-merge)

AskUserQuestion「PR を作ってマージする」/「ここで終了 (後で `/ms-event-merge`)」。

マージする場合: `~/.claude/skills/ms-event-merge/SKILL.md` を Read して実行する。
base = `EVENT_BRANCH`、head = `DEV_BRANCH`、RESOURCE_SUBDIR / PREVIEW_DIR / IPA_PATH、**`MODE_LABEL = "four cut"`** を渡す。
サブスキルの拒否条件 (base が main 等) に当たったらその理由を表示して終了する。

### 8. 完了報告

最終の状態表と、次にやること (配布サイトの QR 共有、実機で 4 枚撮影して印刷まで確認) を 1〜2 行で示す。
`grid` レイアウトを使った場合は、セル矩形経路のコードがこの案件ブランチ限定であること (main には入れない) を添える。

## Technical Notes

- **なぜ Photo 用と別の親スキルか**: 工程は同じだが、4cut は素材がペア (フレーム + サムネイル)、サイズが 2 つ (outputSize / resultSize)、合成レイアウトが用紙 (KG ハーフ / L 判) とフレームごとに変わるため、Step 3 / 4 の中身が大きく違う。共通工程 (ブランチ / pbxproj / 書き出し / マージ) は同じサブスキルとスクリプトを使う
- **2x2 (L 判) の合成コードは main に無い**: `ms-fourcut-frames` が BABYMONSTER ブランチ 3da6295a 由来のパッチを案件ブランチに当てる。main や dev への取り込みは行わない (ユーザー方針)。main 側で `MSFrame.swift` / `MSComposerFourCut.swift` が変わってパッチが当たらなくなったら `fourcut_cell_layout.patch` を作り直す
- **コミットのタイミング**: フレーム差し替え (Step 3) の直後ではなくプレビュー (Step 4) の後。差し替えのやり直しを `git checkout --` だけで戻せるようにするため
- **イベントブランチは main にマージしない**: `ms-event-merge` は base が main なら実行を拒否する
- **既存スキルとの関係**: `ms-event-branch` / `ms-event-merge` / `xcode-adhoc-export` / `mirrorsnap-upload` は Photo 用と共通。`ms-photo-frames/references/` の検査 / pbxproj スクリプトも共用する
