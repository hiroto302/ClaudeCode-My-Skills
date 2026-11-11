# 作業の進め方

- 変更は小さく。1回の作業では1つの機能か修正だけを行う
- エディタでの確認が必要なときは、確認手順を箇条書きで伝える
- 機能の仕様は `Docs/Specs/<機能名>.md` に書く。新しい画面や機能を作るときに一緒に作り、テストの確認項目にする
{{#test-sheet}}
  - `Docs/Specs` や `Docs/ProductOverview.md` の仕様を変えたら、`/test-sheet cases` で `Docs/Test/TestCases.yaml` も更新する
{{/test-sheet}}
- テストは Unity に依存しないロジック（Core）に対して、EditMode テスト（Test Framework）で書く
  - Core のロジックを追加・変更したら、同じ作業でテストも追加・更新し、全件通ってからコミットする
  - 置き場所・書き方・実行方法は `Docs/Testing.md`
