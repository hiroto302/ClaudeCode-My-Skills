---
name: ms-event-merge
description: MirrorSnap の開発ブランチ (dev/<event>) をイベントブランチ (<event>) へ PR 経由でマージする。main への誤マージを拒否する。「/ms-event-merge」「イベントブランチにマージして」と言った時にトリガーする。
allowed-tools: Bash, Read, AskUserQuestion
---

# ms-event-merge

開発ブランチ `dev/<YYMMDD>_<event>` を、その派生元であるイベントブランチ `<YYMMDD>_<event>` へ
GitHub PR を作成してマージするスキル。**base が `main` の場合は何があっても実行しない。**

## Trigger

ユーザーが `/ms-event-merge [--base <event>] [--head dev/<event>]` と入力した時、または「イベントブランチにマージして」等と依頼された時に実行する。

## Configuration

`~/.claude/skills/ms-photo-event/config.json` (共通。無ければ既定値): `remote` (既定 `origin`)、`devBranchPrefix` (既定 `dev/`)。

## 引数と状態

| 名前 | 親から渡される場合 | 単独実行時の決め方 |
|------|-------------------|-------------------|
| `DEV_BRANCH` (head) | 渡される | `--head` 引数、無ければ `git rev-parse --abbrev-ref HEAD` |
| `EVENT_BRANCH` (base) | 渡される | `--base` 引数、無ければ `${DEV_BRANCH#dev/}` (接頭辞を外す) |
| `RESOURCE_SUBDIR` | 渡される (PR タイトルに使う) | `MirrorSnap/Resources/Frames/` または `MirrorSnap/Resources/Frames/FourCut/` 配下で最近追加されたディレクトリ、無ければ EVENT_NAME |
| `MODE_LABEL` | 渡される (`photo mode` / `four cut`) | `MSSettingManager.swift` の `availableAppModes()` が `MSFourCut.self` だけなら `four cut`、それ以外は `photo mode` |
| `PREVIEW_DIR` / `IPA_PATH` | 渡される (PR 本文に使う) | 不明なら「-」 |

## 進捗表示ルール

各ステップで **必ず** `### Step {番号}: {ステップ名}` 形式のヘッダーと結果サマリーを表示すること。

| Step | ヘッダー | 表示内容 |
|------|---------|---------|
| 0 | `### Step 0: 設定読み込み` | remote / devBranchPrefix |
| 1 | `### Step 1: ブランチ状態の確認` | **base / head を太字で表示**、clean tree、未 push コミット数、拒否理由 (あれば) |
| 2 | `### Step 2: push` | `git push -u` の結果 |
| 3 | `### Step 3: PR 作成` | AskUserQuestion → PR URL |
| 4 | `### Step 4: ラベル確認` | `case` ラベルの付与状況 |
| 5 | `### Step 5: マージ確認` | PR の base / head / コミット一覧 / 変更ファイル数、AskUserQuestion |
| 6 | `### Step 6: マージ実行` | `gh pr merge` の結果 |
| 7 | `### Step 7: ローカル同期と報告` | イベントブランチへの切替と pull 結果、最終表 |

## Workflow

### 0. 設定読み込み

config.json を読む (無ければ既定値)。`gh auth status` が失敗したら `gh auth login` を案内して終了。

### 1. ブランチ状態の確認

```bash
git fetch {remote} --prune
git rev-parse --abbrev-ref HEAD
git status --porcelain --untracked-files=no
git rev-list --count {remote}/{DEV_BRANCH}..{DEV_BRANCH} 2>/dev/null || echo "not pushed"
git merge-base --is-ancestor {EVENT_BRANCH} {DEV_BRANCH} && echo "based-on-event" || echo "NOT based on event"
git log --oneline {EVENT_BRANCH}..{DEV_BRANCH}
```

以下のいずれかに該当したら **質問せずに理由を表示して終了する** (拒否条件):

| 条件 | 理由 |
|------|------|
| base が `main` または `master` | イベントブランチの変更を main に入れてはいけない |
| base が `^[0-9]{6}_` に一致しない | イベントブランチではない (8 桁 `^[0-9]{8}_` は旧形式として**警告のみ**で続行) |
| head が `{devBranchPrefix}{base}` と一致しない | base と head の対応が取れていない |
| 追跡ファイルに未コミット変更がある | コミット漏れの可能性 |
| `git merge-base --is-ancestor base head` が false | dev がイベントブランチから派生していない |
| `git log base..head` が空 | マージするコミットがない |

### 2. push

```bash
git push -u {remote} "{DEV_BRANCH}"
```

base がリモートに無い (`git ls-remote --heads {remote} {EVENT_BRANCH}` が空) 場合は
AskUserQuestion「イベントブランチも push する」/「中止」の上で `git push -u {remote} "{EVENT_BRANCH}"`。

### 3. PR 作成

1. `references/pr_body.md` を Read し、プレースホルダを置換した本文を heredoc で `/tmp/ms-event-merge-body.md` に書く
   - `__SUMMARY__`: 1〜2 行の日本語要約 (例: 「<Subdir> 案件向けに Photo Mode のフレームとイベント設定を差し替えました」、4cut なら「<Subdir> 案件向けに 4cut Mode のフレーム (L 判 2x2) とイベント設定を差し替えました」)
   - `__COMMITS__`: `git log --format='- %s' {EVENT_BRANCH}..{DEV_BRANCH}` の出力
   - `__PREVIEW_DIR__` / `__IPA_PATH__`: 分かる範囲で。不明なら `-`
   - `- [x] case` のチェックは**必ず残す** (label-checker がこの文字列で `case` ラベルを付ける)
2. AskUserQuestion で base / head / タイトル / 本文を表示して「作成する」/「キャンセル」
3. 作成:
   ```bash
   gh pr create --base "{EVENT_BRANCH}" --head "{DEV_BRANCH}" \
     --title "Add: {RESOURCE_SUBDIR} {MODE_LABEL} frames and event settings" \
     --body-file /tmp/ms-event-merge-body.md
   ```
   PR タイトルは英語のみ (リポジトリ規約)。既に同じ head の PR が開いていれば `gh pr list --head {DEV_BRANCH}` で見つけてそれを使う。

### 4. ラベル確認

`label-checker.yml` が PR 本文の `- [x] case` を見て `case` ラベルを付ける (opened / edited 時)。
10 秒間隔で最大 60 秒待ち、付かなければ手動で付ける:

```bash
gh pr view {PR番号} --json labels -q '.labels[].name'
gh pr edit {PR番号} --add-label case      # 付いていない場合のみ
```

### 5. マージ確認

```bash
gh pr view {PR番号} --json number,title,baseRefName,headRefName,commits,files,url
```

AskUserQuestion で以下を表示して確認する:

- **base: `{baseRefName}` ← head: `{headRefName}`** (ここで再度 base が main でないことを確認する)
- コミット一覧 (件名)
- 変更ファイル数
- PR URL

選択肢: 「マージする」「後で (PR は残す)」「キャンセル (PR を close する)」

### 6. マージ実行

```bash
gh pr merge {PR番号} --merge
```

`--delete-branch` は付けない (dev ブランチの削除は Step 7 で別途確認する)。
マージ後に `gh pr view {PR番号} --json state,mergedAt` で `MERGED` を確認する。

### 7. ローカル同期と報告

```bash
git switch "{EVENT_BRANCH}"
git pull --ff-only {remote} "{EVENT_BRANCH}"
```

AskUserQuestion「dev ブランチを削除する (ローカル + リモート)」/「残す」。削除時:

```bash
git branch -d "{DEV_BRANCH}"
git push {remote} --delete "{DEV_BRANCH}"
```

最終表: PR URL / base / head / マージコミット sha / 現在のブランチ。

## Technical Notes

- **なぜ PR 経由か**: 既存運用 (PR #218, #220, #225 など) と同じ。履歴にレビュー痕跡が残り、`case` ラベルで案件 PR として集計できる
- **label-checker**: `.github/workflows/label-checker.yml` + `.github/scripts/label-logic.js`。本文中の `- [x] case` / `- [x] product` の有無でラベルを同期する。本文を後から編集 (edited) しても再実行される
- **拒否条件は AskUserQuestion にしない**: 「本当に main にマージしますか」と聞くと押し間違いの余地が残る。main が base になる経路を最初から塞ぐ
- **`gh pr merge --merge`**: マージコミットを作る (squash / rebase にしない)。イベントブランチ上の履歴を dev のコミット単位で残すため
- イベントブランチ自体を main にマージすることはこのスキルでは扱わない (そもそも行わない運用)
