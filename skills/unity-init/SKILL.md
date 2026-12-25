---
name: unity-init
description: Unity プロダクトに共通ルール（.claude/rules）と土台（CLAUDE.md の骨組み・Docs・.gitignore/.gitattributes・Core/Tests の asmdef）を展開する。新規プロダクトの立ち上げ（init）と、既存リポジトリのルールをテンプレートの最新に揃える（update）の 2 モード。「/unity-init」「Unity の土台を入れて」「ルールを揃えて」と言った時にトリガーする。
allowed-tools: Bash, Read, Write, Edit, AskUserQuestion
---

# unity-init

どの Unity プロダクトでも使う共通ルールと土台を、対象リポジトリに展開するスキル。
**`~/.claude/skills/unity-init/templates/` が唯一の正。** ルールを直すときはテンプレート側を直し、各リポジトリには `update` で配る（リポジトリ側だけ直すと次の update で上書きされる）。

`.claude/rules/` は毎セッション自動で読まれ、git でチームにも届く。Skill は呼んだときしか読まれないので、ルール本体は Skill の中ではなくリポジトリに置く。

## Trigger
ユーザーが `/unity-init [init|update] [path]` と入力した時、または「Unity の土台を入れて」「ルールを揃えて」等と依頼された時に実行する。

## Configuration
設定ファイルは無い。展開する内容は `templates/` 以下で決まる。

| ディレクトリ | 中身 | いつ入る |
|---|---|---|
| `templates/base/` | `.claude/rules/unity/*`、`CLAUDE.md`、`Docs/Testing.md`・`Unity-ClaudeCode-Setup.md`・`Libraries.md`、`.gitignore`、`.gitattributes`、Core / Tests の asmdef | 常に |
| `templates/r3/` | `.claude/rules/libraries/r3.md` | tag `r3` |
| `templates/unitask/` | `.claude/rules/libraries/unitask.md` | tag `unitask` |
| `templates/dotween/` | `.claude/rules/libraries/dotween.md` | tag `dotween` |
| `templates/sre/` | `.claude/rules/SRE.md`（AWS IAM の Permissions Boundary） | tag `sre` |
| `templates/test-sheet/` | `Docs/TestSheet.md`、`Docs/Test/`（xlsx テンプレート・空の `TestCases.yaml`）、`Tools/TestSheet/*.py`、`.claude/skills/test-sheet/` | tag `test-sheet` |
| （ディレクトリなし） | `Docs/Libraries.md` の Unity Recorder の節 | tag `recorder` |
| （ディレクトリなし） | `CLAUDE.md` の骨組みを個人開発向けにする（アドオンは聞かない） | tag `personal`（init のみ） |

テンプレートの書き方は Technical Notes。

## 引数と状態
| 名前 | 決め方 |
|------|--------|
| `TARGET` | 第 2 引数のパス。無ければ `git rev-parse --show-toplevel` |
| `MODE` | 第 1 引数（`init` / `update`）。無ければ `$TARGET/.claude/rules/unity/` があれば `update`、無ければ `init`（Step 1 で確認） |
| `UNITY_VERSION` | `$TARGET/ProjectSettings/ProjectVersion.txt` の `m_EditorVersion` |
| `PRODUCT_NAME` | 既定は `basename $TARGET` |
| `ROOT_NAMESPACE` | 既定は既存の `*.Core.asmdef` の `rootNamespace` から `.Core` を外した値。無ければ `PRODUCT_NAME` から推定（Step 2） |
| `TAGS` | 選んだ用途・ライブラリ・アドオン（`personal,r3,unitask,dotween,recorder,sre,test-sheet` の部分集合） |
| `STAGE` | `render.sh` が描画した一時ディレクトリ。Step 5 の最後に消す |

## 進捗表示ルール
各ステップの実行時に、**必ず** `### Step {番号}: {ステップ名}` 形式のヘッダーと結果サマリーを表示すること。
| Step | ヘッダー | 表示内容 |
|------|---------|---------|
| 0 | `### Step 0: 対象の確認` | TARGET、Unity のバージョン、未コミット変更の有無、Test Framework の有無 |
| 1 | `### Step 1: モードの決定` | 自動判定の結果と AskUserQuestion |
| 2 | `### Step 2: 情報の収集` | 用途 / ROOT_NAMESPACE / PRODUCT_NAME / TAGS / asmdef の有無 の表 |
| 3 | `### Step 3: 描画` | render.sh の表（STATUS / CLASS / PATH） |
| 4 | `### Step 4: 差分の確認` | DIFF の diff、merge の足りない行、SKIP 一覧、AskUserQuestion |
| 5 | `### Step 5: 適用` | apply.sh の出力 |
| 6 | `### Step 6: 仕上げ` | init のみ。TODO と次の作業 |
| 7 | `### Step 7: 結果を報告` | 作成 / 上書き / 追記 / スキップ / テンプレート外 の表 |

## Workflow

### 0. 対象の確認
```bash
test -f "$TARGET/ProjectSettings/ProjectVersion.txt" && sed -n 's/^m_EditorVersion: *//p' "$TARGET/ProjectSettings/ProjectVersion.txt"
git -C "$TARGET" status --porcelain | head
grep -q '"com.unity.test-framework"' "$TARGET/Packages/manifest.json" && echo "test-framework: あり" || echo "test-framework: なし"
```
- `ProjectVersion.txt` が無ければ「Unity プロジェクトではありません」と伝えて終了
- 未コミットの変更があっても続行できるが、この作業の差分が混ざらないよう、先にコミットすることを勧める
- Test Framework が無ければ警告する（Tests の asmdef が `UnityEngine.TestRunner` を参照するので、Package Manager で Test Framework を入れるまでコンパイルエラーになる）

### 1. モードの決定
`$TARGET/.claude/rules/unity/` の有無で自動判定し、AskUserQuestion で確認する: 「init（新規に展開）」「update（既存のルールをテンプレートに揃える）」「中止」。

### 2. 情報の収集
0. **用途**（init のみ）: AskUserQuestion で「会社の案件」「個人開発」を聞く。「個人開発」なら `TAGS` に `personal` を足す
   - update では聞かない（`personal` が効くのは seed の `CLAUDE.md` だけで、update では触らないため）
1. **ROOT_NAMESPACE**
   ```bash
   find "$TARGET/Assets" -maxdepth 4 -name '*.Core.asmdef' -exec sed -n 's/.*"rootNamespace": *"\(.*\)\.Core".*/\1/p' {} \;
   ```
   - 見つかればそれを既定にする。無ければ `PRODUCT_NAME` から推定する: 末尾の `_Content_Unity` / `_Unity` を落とし、`_` を `.` にする（例: `STPR_MeetAndGreet_Content_Unity` → `STPR.MeetAndGreet`）
   - AskUserQuestion で確定する。`^[A-Z][A-Za-z0-9]*(\.[A-Z][A-Za-z0-9]*)*$` に一致しなければ聞き直す
2. **PRODUCT_NAME**: `basename "$TARGET"` を既定に、AskUserQuestion で確定する（ROOT_NAMESPACE と同じ質問にまとめてよい）
3. **ライブラリ**（multi-select。検出できたものを既定 ON にする）
   | 選択肢 | 検出 |
   |---|---|
   | R3 | `grep -q '"com.cysharp.r3"' Packages/manifest.json` |
   | UniTask | `grep -q '"com.cysharp.unitask"' Packages/manifest.json` |
   | DOTween Pro | `test -d Assets/Plugins/Demigiant` |
   | Unity Recorder | `grep -q '"com.unity.recorder"' Packages/manifest.json` |
   - update では、既に `.claude/rules/libraries/r3.md` / `unitask.md` / `dotween.md` があるものも既定 ON にする
4. **アドオン**（multi-select）。用途が「個人開発」なら聞かず、どちらも OFF にする
   | 選択肢 | 既定 | update での既定 |
   |---|---|---|
   | test-sheet（社内のテスト成果物シート。`Docs/TestSheet.md`・`Tools/TestSheet`・`/test-sheet` スキル） | ON | `Tools/TestSheet` の有無 |
   | SRE（AWS IAM の Permissions Boundary のルール。AWS を使うプロダクトだけ） | OFF | `.claude/rules/SRE.md` の有無 |
5. **asmdef を作るか**: init で Core の asmdef が無いときだけ聞く（既定: 作る）。作らないなら Step 5 で `Assets/` 配下を適用しない
6. 集めた値を表で表示する

### 3. 描画
```bash
bash ~/.claude/skills/unity-init/references/render.sh \
  --target "$TARGET" --root-ns "$ROOT_NAMESPACE" --product "$PRODUCT_NAME" --tags "$TAGS"
```
出力の表（STATUS / CLASS / PATH）をそのまま表示し、最終行の `STAGE:` のパスを控える。エラー（`{{` の残り）が出たらテンプレートの不備なので、直してから続ける。

| CLASS | 意味 | 対象にあるとき |
|---|---|---|
| sync | テンプレートが正（rules、Testing.md、TestSheet.md、Tools、test-sheet の SKILL.md など） | DIFF なら diff を見せて上書き |
| seed | プロダクトが育てる（CLAUDE.md、Libraries.md、asmdef、TestCases.yaml、mcp-snippets.md、mcp/*） | 触らない（SKIP） |
| merge | 行の集合（.gitignore、.gitattributes） | 足りない行だけ末尾に追記 |

### 4. 差分の確認
- sync の `DIFF`: ファイルごとに `diff -u "$TARGET/<path>" "$STAGE/<path>"` を表示する
- merge の `MISSING:n`（n > 0）: 足りない行を表示する
  ```bash
  comm -13 <(grep -v '^[[:space:]]*$' "$TARGET/.gitignore" | grep -v '^#' | sort -u) <(grep -v '^[[:space:]]*$' "$STAGE/.gitignore" | grep -v '^#' | sort -u)
  ```
- seed で対象に既にあるもの: SKIP の一覧として表示する
- テンプレートに無いが対象にあるもの（選ばなかった tag の `libraries/*.md` や `SRE.md`）: 「テンプレート外」として表示するだけで、消さない
  ```bash
  ls "$TARGET/.claude/rules/libraries" "$TARGET/.claude/rules" 2>/dev/null
  ```
- 適用するものが 1 つも無ければ「最新です」と伝えて Step 7 へ
- AskUserQuestion: 「すべて適用」「ファイルごとに選ぶ」「中止」。「ファイルごとに選ぶ」なら DIFF / MISSING のファイルを 1 つずつ確認する

**確認なしに上書きしない。** 中止なら `rm -rf "$STAGE"` して終了する。

### 5. 適用
```bash
bash ~/.claude/skills/unity-init/references/apply.sh --stage "$STAGE" --target "$TARGET" <相対パス>...
rm -rf "$STAGE"
```
- 渡すのは、sync の NEW / DIFF（承認したもの）、seed の NEW、merge の NEW / MISSING（承認したもの）
- `Assets/` 配下の asmdef は `.meta` を作らない。次に Unity Editor で開いたときに生成されるので、そのときに `.meta` も一緒にコミットするよう伝える
- 失敗したらエラーをそのまま表示し、どこまで適用したかを明示して終了する

### 6. 仕上げ（init のみ）
次を案内する:
- `CLAUDE.md` の `TODO:` を埋める（プロダクト概要・決めごと・Docs の表）
- ライブラリをまだ入れていなければ `Docs/Libraries.md` の手順で入れる（R3 を選んだなら NuGetForUnity → R3.Unity → R3 本体の順）
- `Docs/Testing.md` の「初めて入れるとき」の 3（コンパイルエラーがないことと Play の確認）
- test-sheet を選んだなら、`uv` が入っていることと、`Docs/Test/TestCases.yaml` の `meta`（作成者・作成日）と `requirements` を書く
- `git -C "$TARGET" status --short` を表示する

### 7. 結果を報告
| 区分 | ファイル |
|---|---|
| 作成 | … |
| 上書き | … |
| 追記 | … |
| スキップ（seed で既存） | … |
| テンプレート外（消していない） | … |

次にやること: Unity Editor で開いて `.meta` を生成 → コンパイルエラーがないことを確認 → コミット。

## Technical Notes
- **テンプレートの文法**（`references/render.sh` が解決する）
  - プレースホルダ: `{{ROOT_NAMESPACE}}` `{{PRODUCT_NAME}}` `{{UNITY_VERSION}}`。本文とファイル名の両方で使える（例: `Assets/Scripts/Core/{{ROOT_NAMESPACE}}.Core.asmdef`）
  - 条件ブロック: `{{#r3}}` 〜 `{{/r3}}` は tag を選んだときだけ残る。`{{#!r3}}` 〜 `{{/!r3}}` は選ばなかったときだけ残る。マーカーは単独行に書く。入れ子はできない
  - 描画後に `{{` が残っていたらエラーにする（置換漏れ・閉じ忘れの検出）
  - `Docs/Testing.md` の `<ルート namespace>` は説明文なので置換しない
- **3 クラスの理由**: rules や Testing.md にプロダクト固有の行を足すと update で消える。プロダクト固有のことは `CLAUDE.md` か `Docs/Specs/` に書く。逆に CLAUDE.md や Libraries.md は骨組みだけ渡してプロダクト側で育てるので、update では触らない
- **tag ごとの差し込み先**: `r3` は rules の `design.md`（通知の手段）と Tests asmdef（`R3.dll`）と Libraries.md と CLAUDE.md、`unitask` と `dotween` は Libraries.md と CLAUDE.md、`recorder` は Libraries.md だけ、`test-sheet` は `workflow.md`（`/test-sheet cases`）と `.gitignore`（`Docs/Test/Output/`）と CLAUDE.md、`sre` はファイルの有無だけ、`personal` は CLAUDE.md だけ（プロダクト概要の TODO と Docs の表）
- **`.meta`**: Assets 配下に置くのは asmdef 2 つだけ。Unity が生成するので Skill では作らない。それ以外の展開先（`.claude/`、`Docs/`、`Tools/`、ルート）は Unity の管理外
- **テンプレートを直したら**: `/unity-init update` を各リポジトリで実行して配る。`/sync-skills` でスキルのリポジトリにもコミットする
