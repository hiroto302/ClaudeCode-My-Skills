# mcp ケースの実施メモ

`/test-sheet run mcp` で Editor を操作してケースを判定するときの、道具と注意点。

## 道具

- `mcp/ev.sh -e '<C#>'`: 起動中の Editor に C# を eval させ、result だけを出す。`mcp/prelude.cs` の関数が使える
  - Play 中のドメインリロードで unity-editor-mcp の MCP ツールは切れるので、Play 中の操作はすべて `unity` CLI（`unity command ...`）で行う。ev.sh も CLI を使う
- `mcp/prelude.cs` の主な関数
  - `Go(パスの末尾)` / `Pos(パスの末尾)`: 表示中の UI 要素と、その中心の座標
  - `Tap(x, y)` / `TapAt(パスの末尾)` / `TapBtn(ラベル)`: uGUI のレイキャストで一番上にある要素に down / up / click を送る。何に当たったかを返す（`hit=...`）
  - `Texts(パスの末尾)`: 表示中の TMP の文言。`Buttons()`: 表示中のボタンと座標・押せるか
  - `Color(パスの末尾)`: Graphic の色（#RRGGBB）
  - `Priv(obj, フィールド名)`: private フィールドを読む
  - プロダクトの型を使う関数（今の画面の状態を返す、無操作で戻る秒数をその Play の間だけ変える、設定画面の処理を直接呼ぶ、など）は `prelude.cs` の末尾に足す。eval のコードは using を書けないので、型名は完全修飾にする

## 始める前

1. `unity status` で Editor が ready か確かめる
2. `unity command set_autotick` を呼ぶ（Editor が非フォーカスでもフレームを進める）
3. このプロダクトが使う PlayerPrefs（キーは `Docs/Operations.md` と設定のクラスで確かめる）を読んで控える
4. `git diff --stat` を控える（終わったあとに比べる）
5. `unity command editor_play` のあと、ev.sh が通るまで数秒おきに待つ（ドメインリロード中はタイムアウトする）
6. 無操作で最初の画面に戻る機能があるなら、その秒数を長くしておく。Tap は Input System を通らないので、無操作のタイマーが戻らず途中で戻されるため

## 注意点

- **Editor が非フォーカスだと、`simulate_pointer` / `simulate_key` の押下は Input System のアクションに届かない**（InputSystem.QueueStateEvent でも処理されない）。押下は Tap で代える
  - Input System の入力そのものが条件のケース（操作で無操作のタイマーが戻る など）は 未実施 にして、人に確認してもらう
  - キー入力で開く画面（設定画面の Esc など）は、処理を直接呼ぶ関数を `prelude.cs` に足して使う（note に書く）
- キーボードを開いた直後や画面が変わった直後は、同じ eval の中で続けて Tap しても当たらない。eval を分けて 0.8 秒ほど待つ
- プルダウンの項目はリストの表示範囲の外にあると当たらない。`ScrollRect.verticalNormalizedPosition` で見える位置にしてから Tap する
- 秒数の設定を変えても、次に操作するか画面が変わるまでは前の秒数で数えることがある。画面に入り直してから確かめる
- 待つときは `unity command wait_for -- --condition '{"member":"<プロパティ名>","findType":"<完全修飾の型名>","op":"equals","value":"<値>"}' --timeout_s 45`
- 再起動の代わりは `editor_stop` → `editor_play`
- `capture_game_view` の `save_path` はプロジェクト内（Assets の下）に書かれ、アセットができる。撮ったらスクラッチパッドへ移し、できた .meta とフォルダを消す
- サーバーに送る操作（アップロードなど）は、テスト用の接続先になっていることを先に確かめる

## 終わったら

1. `editor_stop`
2. 控えた PlayerPrefs を書き戻す（消したキーも含めて）
3. Input System の設定を変えたら `InputSystem.settings = ScriptableObject.CreateInstance<InputSettings>()` で戻す
4. `git diff --stat` が始める前と同じで、新しいファイルができていないことを確かめる
