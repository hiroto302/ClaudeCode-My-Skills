# テスト（EditMode）

Unity に依存しないロジック（Core）を、Unity Test Framework の EditMode テストで確かめるための手順と決まり。

- `<ルート namespace>` は、CLAUDE.md の namespace の規約（`<ルート namespace>.<役割>`）の、`<役割>` より前の部分
- View（色・アニメーション・スクロール位置など、見た目と Unity の動き）はテストの対象外。エディタで確認する
{{#test-sheet}}
- 社内のテスト成果物シート（テストケース・実施結果）への記入は `Docs/TestSheet.md`
{{/test-sheet}}

## 構成

```
Assets/
├─ Scripts/
│   ├─ Core/                    ← <ルート namespace>.Core.asmdef（テスト対象）
│   └─ View/ Data/ ...          ← Assembly-CSharp（asmdef なし）
└─ Tests/
    └─ EditMode/                ← <ルート namespace>.Tests.EditMode.asmdef
        └─ <Core のクラス名>Test.cs
```

- テスト用の asmdef は Assembly-CSharp を参照できない。そのため、テスト対象の Core だけを asmdef に分けている
- Core の asmdef は Auto Referenced なので、Assembly-CSharp 側（View など）はそのまま Core を使える。逆向き（Core → View / Data）は参照できない
- 2 つの asmdef は一度作れば、あとはテストの `.cs` を足すだけ

### Core の asmdef

| Inspector の項目 | 設定 | 理由 |
|---|---|---|
| Name / Root Namespace | `<ルート namespace>.Core` | フォルダと namespace に揃える |
| Auto Referenced | ✔ | Assembly-CSharp から使えるようにする |
| No Engine References | ✔ | Core で `UnityEngine` を使うとコンパイルエラーにして、「ロジックは Unity を知らない」を守る |
| Override References | ✘ | NuGet などの DLL（R3 など）を自動で参照させる |

### EditMode テストの asmdef

| Inspector の項目 | 設定 | 理由 |
|---|---|---|
| Name / Root Namespace | `<ルート namespace>.Tests.EditMode` / `<ルート namespace>.Tests` | |
| Assembly Definition References | `<ルート namespace>.Core`、`UnityEngine.TestRunner`、`UnityEditor.TestRunner` | テスト対象と Test Framework を使う |
| Override References | ✔ | NUnit を明示して使う |
| Assembly References | `nunit.framework.dll` ＋ Core が公開している型の DLL（R3 を使っているなら `R3.dll`） | 下の「つまずきどころ」 |
| Platforms | Editor だけ | ビルドしたアプリに入れない |
| Define Constraints | `UNITY_INCLUDE_TESTS` | Test Framework があるときだけコンパイルする |
| Auto Referenced | ✘ | アプリのコードからテストを参照させない |

## 初めて入れるとき

1. Project ウィンドウで `Assets/Scripts/Core/` を開き、Create → Scripting → Assembly Definition。上の表のとおり設定して **Apply**
2. `Assets/Tests/` を作って開き、Create → Testing → Test Assembly Folder。できたフォルダを `EditMode` にし、asmdef を上の表のとおり設定して **Apply**
3. コンパイルエラーがないことと、Play して今まで通り動くことを確認する

## テストを足す手順

1. `Docs/Specs/<機能名>.md` から、ロジックが受け持つ確認項目を拾う（仕様書が無ければ先に書く）
2. `Assets/Tests/EditMode/<Core のクラス名>Test.cs` を作る
3. Test Runner で全件 green を確認する
4. 仕様書の冒頭のファイル一覧に、テストファイルを書き足す

## 書き方の決まり

- テスト名は仕様の文をそのまま日本語で書く（どの仕様が壊れたかが Test Runner の一覧で分かる）
- 1 つのテストは「準備 → 実行 → 確認」の順に書く
- テスト対象は `[SetUp]` で毎回 `new` し、`IDisposable` なら `[TearDown]` で `Dispose` する（テスト同士で状態を持ち越さない）
- 表になっている仕様（入力と結果の対応など）は `[TestCase]` で並べる
- 確認は `Assert.That(実際の値, Is.EqualTo(期待する値))` の形で書く
- 乱数・時刻などは、外から固定した値を渡して結果を再現できるようにする（シードを固定した `System.Random` など）

## 実行方法

- Unity: Window → General → Test Runner → EditMode → Run All
- Claude Code: `unity-editor-mcp` の `run_tests`（mode: editor）

## つまずきどころ

- **`CS0012: The type '...' is defined in an assembly that is not referenced`**
  - テスト用 asmdef は Override References なので、自動で参照される DLL がない。Core の public なメンバーが外部 DLL の型（R3 の `ReadOnlyReactiveProperty` など）を使っていると、その DLL をテスト側の Assembly References にも足す必要がある
- **Core で `using UnityEngine;` がエラーになる**
  - No Engine References の効果で、意図どおり。`Mathf` → `System.Math` / `MathF`、`UnityEngine.Random` → `System.Random` のように置き換えるか、その処理を View 側に置く
- **Core から View / Data のクラスが見えない**
  - 依存の向きが逆になっている。Core に必要な値は、View / Data 側から引数やコンストラクタで渡す

## 実装するときのチェックリスト

- [ ] 「判断」（条件分岐・計算・状態の変化）は Core の普通の C# クラスに置いたか
- [ ] MonoBehaviour は、入力を Core のメソッドにつなぐことと、Core の状態を表示することだけになっているか
- [ ] Core で `UnityEngine` を使っていないか
- [ ] 乱数・時刻・保存先のように結果が変わるものは、外から渡せるようにしたか
- [ ] static な状態やシングルトンを増やしていないか
- [ ] 状態はメソッドで変え、外には読み取り専用で見せているか
- [ ] Core を変えたら、テストも足すか直すかして、全件通したか

## 参考

- [Unity Test Framework（Unity Manual 6000.3）](https://docs.unity.com/en-us/engine/6000.3/manual/programming-environment/test-framework-introduction)
- [Edit Mode vs. Play Mode tests](https://docs.unity.com/en-us/engine/6000.3/manual/programming-environment/test-framework-introduction/getting-started/edit-mode-vs-play-mode-tests)
- [Assembly definitions](https://docs.unity3d.com/6000.3/Documentation/Manual/assembly-definition-files.html)
- [Assembly Definition の Inspector の項目](https://docs.unity3d.com/6000.3/Documentation/Manual/class-AssemblyDefinitionImporter.html)
- [NUnit](https://docs.nunit.org/)
