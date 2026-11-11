# テスト成果物シート

社内の品質管理テンプレート「成果物一覧」（Google スプレッドシート）の、要件一覧・テスト計画書・テスト仕様書を、リポジトリの yaml から作るための手順。
**正は `Docs/Test/TestCases.yaml`**。xlsx は生成物なので直接編集しない（シート上で直した内容は yaml に戻す）。

| ファイル | 内容 |
|---|---|
| `Docs/Test/TestCases.yaml` | 正のデータ（要件・テスト観点・テストケース・実施結果） |
| `Docs/Test/QualityDeliverablesTemplate.xlsx` | 社内テンプレート。更新されたら同じ名前で上書きする |
| `Tools/TestSheet/export.py` | yaml をテンプレートに流し込んで xlsx を書き出す |
| `Tools/TestSheet/record.py` | 実施結果（JSON）を yaml の各ケースの `result` に書き込む |
| `Docs/Test/Output/` | 書き出した xlsx（Git では管理しない） |

## Claude Code で作る（/test-sheet）

- `/test-sheet cases`: `Docs/ProductOverview.md`・`Docs/Specs/*.md`・EditMode テストを読んで、テスト観点とテストケースを yaml に足したり直したりする。既にある ID と結果は消さない
- `/test-sheet run`: テストを実施して、結果を yaml の `result` に記録する（`run editmode` / `run mcp` で片方だけ）
  - editmode: `unity-editor-mcp` の `run_tests` で EditMode テストを実行し、`test` に書いたテストの結果で OK / NG を付ける
  - mcp: Play して画面を操作し、部品の値で判定する（手順と注意点は `.claude/skills/test-sheet/mcp-snippets.md`）。PlayerPrefs は終わったら元に戻す
  - manual のケースは実施しない。人が確かめて、yaml の `result` を直す
- `/test-sheet export`: 下の「書き出し方」を実行する
- 引数なしなら両方を順に行う
- 手順の詳細は `.claude/skills/test-sheet/SKILL.md`

## 書き出し方

```sh
uv run Tools/TestSheet/export.py
```

- `Docs/Test/Output/成果物一覧_<YYYYMMDD>.xlsx` ができる
- 初回は uv が openpyxl・pyyaml を自動で取ってくる（スクリプト先頭の `# /// script` に書いてある。プロジェクトに Python の環境は作らない）
- `--source <yaml>` で読み込む yaml を、`--out <xlsx>` で書き出し先を変えられる

## 結果を記録する（record.py）

```sh
uv run Tools/TestSheet/record.py results.json
```

- JSON の形: `{"TC010": {"status": "OK", "by": "谷口", "date": "2026-10-23", "bug": "", "note": ""}}`
- 書き換わるのは各ケースの `result:` の1行だけ（コメントや書き方はそのまま）。存在しない ID や不正な status があると何も書かずにエラーになる
- 人が manual のケースを実施したときは、yaml の `result` を直接直してもよい

## Google スプレッドシートに反映する

1. 共有されているスプレッドシートを開き、ファイル → インポート → アップロードで、書き出した xlsx を選ぶ
2. 「スプレッドシートを置換する」を選ぶ（シートごと入れ替わる）

## yaml の書き方

```yaml
meta:
  requirements_author: 松本      # 要件一覧の作成者
  requirements_created: 2026-10-14
  plan_author: 谷口              # テスト計画書の作成者
  plan_created: 2026-10-23

requirements:           # 要件一覧
  - id: REQ003
    kind: 機能          # 機能 / 非機能
    name: 名前入力機能
    detail: ""          # 要件詳細
    status: 確定        # 確定 / 検討中 / 未確定

viewpoints:             # テスト計画書（テスト観点）
  - id: VP003
    req: REQ003
    text: 名前入力の文字数制限と濁点の変換
    levels: [unit, system]   # unit=単体 / integration=結合 / system=システム
    priority: 高             # 高 / 中 / 低

cases:                  # テスト仕様書（単体〜システムテスト）_テストケース
  - id: TC010
    vp: VP003
    category: [② 入力画面, 名前入力, 文字数]   # 大分類・中分類・小分類
    precondition: 名前が10文字入っている
    steps: 文字キーを押す
    expected: 何も起きない（文字数は10のまま）
    spec: Docs/Specs/NameInput.md#文字数       # 元にした仕様（シートには出さない）
    how: editmode                             # editmode / mcp / manual（シートには出さない）
    test: NameInputTest.<テスト名>            # how: editmode のとき、対応する EditMode テスト
    result:
      status: OK          # 未実施 / OK / NG / 保留 / DROP
      by: Claude（EditMode）
      date: 2026-10-23
      bug: ""             # Backlog のチケット URL
      note: ""

acceptance:             # テスト仕様書（受け入れテスト）。要件ごとに1行
  - req: REQ003
    inner:  {status: OK, reason: ""}   # インナーTU。未実施 / OK / NG / OK（改修済）
    client: {status: 未実施}            # クライアントTU
  - req: REQ008                         # 非機能の要件は「非機能要件」の表に入る
    inner: {status: 確認済み}           # 未確認 / 確認済み / 要検証
    cases: [TC030, TC031]
    note: ""
```

- ID は yaml に書いた値がそのままシートに入る。並び順もシートの行の順になる
- `how` はケースの確かめ方
  - `editmode`: EditMode テストで判定する（Core のロジック）
  - `mcp`: Claude が `unity-editor-mcp` で Editor を操作して判定する（画面遷移・表示文言など）
  - `manual`: 人が見て判定する（アニメーションの見え方、実機での QR 読み取りなど）

## 書き出しの決まり

- テンプレートの表の行（要件 10・観点 10・ケース 40・受け入れ 各10）より多いときは、最後の行の書式・数式・ドロップダウンを写して行を足す。下にある表や結合セルも一緒にずらす
- テスト報告書は数式のまま残し、Google スプレッドシートで再計算させる。観点やケースが増えたら、集計の行と COUNTIF の範囲を広げる
- テスト計画書のテストレベル（単体・結合・システム）は TRUE / FALSE で入る
- それ以外のシート（自動スコアリング・リリース判定チェックリストなど）はテンプレートのまま
