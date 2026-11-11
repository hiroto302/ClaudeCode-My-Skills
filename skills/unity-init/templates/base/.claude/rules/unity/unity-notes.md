# Unity 特有の注意

## パッケージとドキュメント
- 入力は Input System（旧 Input Manager は使わない）
- 新しいパッケージやアセットは、導入する前に相談する
- ライブラリの導入手順は `Docs/Libraries.md` にまとめる。追加・更新したら必ず追記する
- 自作の Editor 拡張は `Docs/EditorTools/` に1ツール1ファイルで書く。足したり変えたりしたら必ず更新する
- Unity Editor の操作は `unity-editor-mcp` / `unity-cli` スキルを使う（セットアップ手順は `Docs/Unity-ClaudeCode-Setup.md`）

## アセットとファイル
- `.meta` は必ずアセットとセットでコミットする。アセットの移動やリネームは Unity エディタ上で行う
- シーンやプレハブなどの YAML は直接編集しない。Editor に接続できるときは `unity-editor-mcp` で操作し、接続できないときはエディタでの作業手順として伝える
- 自作アセットは `Assets/` 直下の種類別フォルダに置く（`Scripts` / `Scenes` / `Prefabs` / `ScriptableObjects` / `Art` / `Audio` / `Fonts` / `Tests`）
- macOS と Windows が混在するため、改行コードは LF に統一する（`.gitattributes` で管理）
