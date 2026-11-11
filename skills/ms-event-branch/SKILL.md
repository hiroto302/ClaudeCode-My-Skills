---
name: ms-event-branch
description: MirrorSnap のイベント用ブランチ (YYMMDD_eventname) を最新の main から作成し、その開発ブランチ (dev/YYMMDD_eventname) を切る。「/ms-event-branch」「イベントブランチを作って」と言った時にトリガーする。
allowed-tools: Bash, Read, Write, AskUserQuestion
---

# ms-event-branch

MirrorSnap のイベントブランチ `<YYMMDD>_<eventname>` を最新の `main` から作成し、
その上に開発ブランチ `dev/<YYMMDD>_<eventname>` を切るスキル。
`ms-photo-event` (親スキル) の Step 2 として呼ばれるほか、単独でも実行できる。

## Trigger

ユーザーが `/ms-event-branch [YYMMDD] <eventname>` と入力した時、または「イベントブランチを作って」等と依頼された時に実行する。

## Configuration

`~/.claude/skills/ms-photo-event/config.json` (スキル家族で共通。無ければ既定値):

| キー | デフォルト | 説明 |
|------|-----------|------|
| `remote` | `origin` | リモート名 |
| `baseBranch` | `main` | イベントブランチの派生元 |
| `devBranchPrefix` | `dev/` | 開発ブランチの接頭辞 |

## 引数と状態

| 名前 | 親から渡される場合 | 単独実行時の決め方 |
|------|-------------------|-------------------|
| `EVENT_DATE` | 渡される | 第 1 引数 (6 桁)。無ければ AskUserQuestion (既定: 今日 `date +%y%m%d`、「イベント開始日」とヒント) |
| `EVENT_NAME` | 渡される | 第 2 引数。無ければ AskUserQuestion |
| `EVENT_BRANCH` | - | `${EVENT_DATE}_${EVENT_NAME}` |
| `DEV_BRANCH` | - | `${devBranchPrefix}${EVENT_BRANCH}` |

終了時に `EVENT_BRANCH` / `DEV_BRANCH` / base sha を表で出力し、後続スキルが使えるようにする。

## 進捗表示ルール

各ステップの実行時に、**必ず** `### Step {番号}: {ステップ名}` 形式のヘッダーと結果サマリーを表示すること。

| Step | ヘッダー | 表示内容 |
|------|---------|---------|
| 0 | `### Step 0: 設定読み込み` | remote / baseBranch / devBranchPrefix |
| 1 | `### Step 1: リポジトリ状態の確認` | リポジトリ root、現在のブランチ、未コミット変更の有無、fetch 結果 |
| 2 | `### Step 2: main を最新化` | 更新前後の sha、FF 可否 |
| 3 | `### Step 3: ブランチ名の決定` | EVENT_BRANCH / DEV_BRANCH、検証結果、ローカル/リモートの存在 |
| 4 | `### Step 4: stale な dev ブランチの検出` | `dev` ブランチの sha / 日付 / マージ済み判定、AskUserQuestion |
| 5 | `### Step 5: 確認` | AskUserQuestion (作成する / キャンセル) |
| 6 | `### Step 6: ブランチ作成` | 作成したブランチ、push 結果 |
| 7 | `### Step 7: 結果を報告` | base sha / EVENT_BRANCH / DEV_BRANCH の表 |

## Workflow

### 0. 設定読み込み

`~/.claude/skills/ms-photo-event/config.json` を読む。無ければ既定値を使う (作成はしない。作成は親スキルの役目)。

### 1. リポジトリ状態の確認

```bash
git rev-parse --show-toplevel          # リポジトリ root
ls "$(git rev-parse --show-toplevel)"/*.xcworkspace   # MirrorSnap.xcworkspace があること
git status --porcelain --untracked-files=no
git fetch {remote} --prune
```

- `.xcworkspace` が無ければ「MirrorSnap のリポジトリで実行してください」と伝えて終了
- 追跡ファイルに未コミット変更があれば AskUserQuestion:
  「中止する」/「`git stash push -m ms-event-branch` で退避して続行する」。
  退避した場合は Step 7 で「`git stash pop` で戻せる」旨を必ず案内する
- `git fetch` が失敗したら (ネットワーク / 認証) エラーを表示して終了。**fetch 無しで進めない**

### 2. main を最新化

`references/branch_status.sh` で状態を取る (読み取り専用):

```bash
bash ~/.claude/skills/ms-event-branch/references/branch_status.sh "{EVENT_BRANCH}" \
  --remote {remote} --base {baseBranch} --dev-prefix {devBranchPrefix}
```

出力の `BASE:` 行の `FF:` で分岐する:

| FF | 対応 |
|----|------|
| `equal` | 何もしない (最新) |
| `yes` | 現在 `main` を checkout 中なら `git merge --ff-only {remote}/main`、それ以外なら `git fetch {remote} main:main` |
| `no` | ローカル main に独自コミットがある。`git log --oneline {remote}/main..main` と `git log --oneline main..{remote}/main` を表示し AskUserQuestion: 「中止する」/「ローカル main を {remote}/main に合わせる (`git branch -f main {remote}/main`。ローカルの独自コミットはブランチから外れる)」。後者は **main を checkout していない時だけ**提示する (checkout 中なら `git switch --detach` してから行う)。**既定で強制はしない** |

### 3. ブランチ名の決定

- `EVENT_BRANCH` が `^[0-9]{6}_[A-Za-z0-9][A-Za-z0-9._-]*$` に一致すること。日付部分は `date -j -f "%y%m%d" "{EVENT_DATE}" "+%Y-%m-%d"` で実在する日付か確認
- 8 桁日付 (`YYYYMMDD_`) が渡されたら「このリポジトリの現行は 6 桁 (`YYMMDD_`)」と伝え、6 桁に直すか確認する
- `branch_status.sh` の `EVENT:` / `DEV:` 行で存在を確認:
  - イベントブランチが **リモートに既にある**: AskUserQuestion「既存ブランチを使う (`git switch --track {remote}/{EVENT_BRANCH}`)」/「中止」
  - イベントブランチが **ローカルにだけある**: 同様に「既存を使う」/「中止」(削除は提案しない)
  - `DEV_BRANCH` が既にある: 「既存の dev ブランチに切り替える」/「中止」

### 4. stale な dev ブランチの検出

`devBranchPrefix` が `dev/` のとき、`dev` という**単独ブランチ**が存在すると Git は `dev/...` を作れない
(`refs/heads/dev` がファイルとして存在し、`refs/heads/dev/` ディレクトリを作れないため)。

`branch_status.sh` の `STALE_PREFIX_BRANCH:` 行で判定する:

| 状態 | 対応 |
|------|------|
| `LOCAL:no` | 何もしない |
| `LOCAL:yes` かつ `MERGED_INTO_REMOTE_BASE:yes` | sha / 日付を示して AskUserQuestion「`git branch -d dev` で削除する (main に取り込み済みなので安全)」/「中止」 |
| `LOCAL:yes` かつ `MERGED_INTO_REMOTE_BASE:no` | `git log --oneline {remote}/main..dev` を表示し、「未マージのコミットがある」ことを明示して AskUserQuestion「それでも `git branch -D dev` で削除する」/「中止」。削除を選んだらもう一度「本当に削除しますか」と確認する |
| `STALE_PREFIX_BRANCH_REMOTE:yes` | リモートにも `dev` がある。削除しても fetch で `{remote}/dev` が復活して衝突するため、**中止**し「`devBranchPrefix` を変えるか、リモートの dev を整理してください」と案内する |

### 5. 確認

AskUserQuestion で以下を表示して確認する:

- 派生元: `{remote}/{baseBranch}` @ `{sha}` (日付と件名)
- 作成するブランチ: `{EVENT_BRANCH}` → `{DEV_BRANCH}`
- イベントブランチを `{remote}` に push するか (既定: push する。後で `ms-event-merge` が PR の base に使うため)

選択肢: 「作成する (push あり)」「作成する (push なし)」「キャンセル」

### 6. ブランチ作成

```bash
git switch -c "{EVENT_BRANCH}" "{remote}/{baseBranch}"
git push -u {remote} "{EVENT_BRANCH}"            # push ありの場合
git switch -c "{DEV_BRANCH}"
```

Step 3 で「既存を使う」を選んだ場合は `switch -c` の代わりに `git switch` / `git switch --track` を使う。
失敗したらエラーをそのまま表示し、どこまで進んだか (作成済みブランチ) を明示して終了する。

### 7. 結果を報告

| 項目 | 値 |
|------|-----|
| base | `{remote}/{baseBranch}` @ `{sha}` |
| EVENT_BRANCH | `{EVENT_BRANCH}` (push: あり/なし) |
| DEV_BRANCH | `{DEV_BRANCH}` (現在のブランチ) |

Step 1 で stash した場合は `git stash pop` の案内を添える。

## Technical Notes

- **fetch は必ず行う**: ローカルの `{remote}/main` は前回 fetch 時点の情報なので、「最新」の判定は fetch 後にしか信用できない
- **`git fetch origin main:main`**: main を checkout していない状態でローカル main を fast-forward する安全な方法。FF できない場合は失敗する (強制しない)
- **`dev` ブランチと `dev/` 接頭辞の衝突**: Git の ref はファイルシステム上のパスなので `dev` と `dev/x` は共存できない (`cannot lock ref` エラー)。このリポジトリには 2025-12-24 時点の古いローカル `dev` (main に取り込み済み) が残っていることがある
- **イベントブランチの日付**: 作成日ではなく**イベント開始日**を付ける運用 (例: `261101_HarryWinston`)
- イベントブランチは `main` にはマージしない。開発ブランチ → イベントブランチのマージは `ms-event-merge` が担当する
