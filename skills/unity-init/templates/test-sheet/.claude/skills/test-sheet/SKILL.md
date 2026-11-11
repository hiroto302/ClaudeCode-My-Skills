---
name: test-sheet
description: 社内のテスト成果物シート（テスト計画書・テスト仕様書）の元になる Docs/Test/TestCases.yaml を、仕様書からテスト観点・テストケースを起こして更新し、xlsx に書き出す。「/test-sheet」「テストケースを作って」「テスト成果物シート」「テスト仕様書を更新して」と言った時にトリガーする。
---

# /test-sheet

`Docs/Test/TestCases.yaml` を正として、社内のテスト成果物シートを作る。yaml の書き方と書き出しの仕組みは `Docs/TestSheet.md`。

引数で動きを選ぶ。引数がなければ `cases` → `export` の順に両方行う。

## cases: 仕様からテスト観点・テストケースを作る

1. 次を読む
   - `Docs/ProductOverview.md`（画面遷移・各画面・設定画面）
   - `Docs/Specs/*.md`（機能ごとの確認項目）
   - `Assets/Tests/EditMode/*Test.cs`（テスト名＝仕様の文）
   - 今の `Docs/Test/TestCases.yaml`
2. 要件（`requirements`）ごとに観点（`viewpoints`）を立て、仕様の確認項目 1 つにつき TC を 1 つ作る
   - 要件は人が決めるもの。足したり変えたりせず、どの要件にも入らない仕様があれば報告する
   - `category` は「画面（① スタート など）・機能・確認項目」の 3 段
   - 前提条件・操作手順・期待結果は、実施する人が仕様書を見なくても OK/NG を決められる具体さで書く（数値・文言・色はそのまま書く）
   - `spec` には元にした仕様の場所（`Docs/Specs/NameInput.md#文字数` など）を書く
   - `how` の決め方
     - 既存の EditMode テストで確かめられる → `editmode`。`test` に `<クラス名>.<メソッド名>` を書く（実在するメソッド名と一致させる）
     - Core のロジックなのにテストが無い → `editmode` にし、`test` は空。最後に「テストが無い Core」として報告する（テストを足すのは別の作業）
     - Editor を操作して、部品の値で判定できる（画面遷移・表示文言・ボタンの押せる/押せない・PlayerPrefs の値など）→ `mcp`
     - 見た目・動き・音・実機・サーバー側でしか確かめられない → `manual`
   - 観点の `levels`: editmode → `unit`、サーバーなど外とのつなぎ → `integration`、画面を通した確認 → `system`（複数可）
   - 観点の `priority`: コンテンツの本筋（入力から出力まで）と外部とのつなぎ（アップロードなど）は 高、表示の細部は 中、演出は 低
3. 既にある項目の扱い
   - 既存の ID と `result` は消さない・振り直さない。仕様が変わった項目は中身だけ直す
   - 新しい ID は、既存の最大の番号の次から振る（VP・TC それぞれ）。yaml の中では観点ごとにまとめて並べてよい（シートの行の順は yaml の順）
   - 仕様から消えた項目は消さず、「削除候補」として報告する
4. 要件ごとに `acceptance` の行が無ければ足す（`inner`・`client` とも 未実施）
5. 対象外: 開発者向けの機能（開発者画面・デバッグ用のショートカット・デバッグ設定のアセット。`Docs/Operations.md` にあるもの）。運営スタッフ用の設定画面と、無操作で最初の画面に戻る機能は対象にする
6. 確かめる
   - ID の重複がない。TC の `vp`、VP と受け入れの `req` が実在する ID を指している
   - `editmode` の `test` が `Assets/Tests/EditMode` のメソッド名と一致する
7. 報告する: 要件ごとの VP 数・TC 数、`how` の内訳、削除候補、テストが無い Core、どの要件にも入らない仕様

## run: テストを実施して結果を記録する

`run editmode` / `run mcp` で片方だけ、`run` だけなら editmode → mcp の順に両方行う。manual のケースは実施せず、最後に人が確かめるケースの一覧（ID・確認する内容）を出す。

### 結果の記録の仕方

- 結果はスクラッチパッドに JSON でためて、`uv run Tools/TestSheet/record.py <results.json>` で yaml に書き込む
  - 形: `{"TC010": {"status": "OK", "by": "Claude（EditMode）", "date": "<今日 YYYY-MM-DD>", "note": ""}}`
  - status は 未実施 / OK / NG / 保留 / DROP。`bug` に Backlog のチケット URL も入れられる
  - 書き換わるのは各ケースの `result:` の1行だけ。存在しない ID や不正な status があると何も書かずにエラーになる
- yaml の `result` を手で書き換えない（record.py を通す）

### editmode

1. `unity-editor-mcp` の `run_tests`（mode: editor）で全件を実行する
2. 結果の FullName（`{{ROOT_NAMESPACE}}.Tests.<クラス名>.<メソッド名>(引数)`）を、ケースの `test`（`<クラス名>.<メソッド名>`）と突き合わせる
   - `[TestCase]` は引数ごとに別の結果になる。全部 Passed なら OK、1つでも落ちたら NG にし、失敗メッセージを note に書く
   - `test` が空のケースは 未実施 のまま、note に「EditMode テスト未作成」
   - `test` に当たる結果が無いときは 未実施 のまま、note にそのことを書く（テスト名が変わった可能性があるので報告する）
3. 実施者は `Claude（EditMode）`

### mcp

道具・始める前と終わったあとの手順・注意点は `mcp-snippets.md`。必ず先に読む。

1. `mcp-snippets.md` の「始める前」を行う（PlayerPrefs と `git diff --stat` を控える）
2. ケースごとに、前提の状態を作る → 操作する（`Tap`・`TapAt`・`TapBtn`）→ 部品の値（文言・色・押せるか・PlayerPrefs など）を読んで期待結果と比べる
   - 判定した値は note に具体的に書く（例: 「枠が #C74673」）
   - 期待結果どおりなら OK、違えば NG（仕様と実装のどちらが正しいか分からないときは 保留）
   - 前提や手順を変えて確かめたとき（秒数を短くした、Esc の処理を直接呼んだ など）は、そのことを note に書く
   - Editor から確かめようがないケースは 未実施 のまま、理由を note に書く
3. 結果は JSON にためて `record.py` で書き込む。実施者は `Claude（MCP）`
4. `mcp-snippets.md` の「終わったら」を行い、PlayerPrefs が元に戻り、`git diff --stat` が変わっていないことを確かめる
5. NG・保留・未実施のケースを、理由と一緒に報告する

## export: xlsx に書き出す

1. `uv run Tools/TestSheet/export.py` を実行する
2. できたファイルのパスと、Google スプレッドシートへのインポート手順（`Docs/TestSheet.md` の「Google スプレッドシートに反映する」）を伝える
