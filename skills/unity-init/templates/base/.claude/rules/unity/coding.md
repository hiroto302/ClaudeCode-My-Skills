# コーディング規約

- クラス／メソッド／プロパティは PascalCase、private フィールドは `_camelCase`
- `[SerializeField]` を付けるフィールドは必ず `private` にする
- namespace は `<ルート namespace>.<役割>` の1段だけにし、`Assets/Scripts/<役割>/` のフォルダと揃える（`<ルート namespace>` はプロダクトの CLAUDE.md で決める）
  - `View`（MonoBehaviour の表示・画面遷移）/ `Core`（Unity に依存しないロジック）/ `Data`（ScriptableObject）/ `Api`（外部のサーバーとの通信）
  - 画面ごとなど、細かくは分けない。新しい役割が出てきたときだけ増やす
- ScriptableObject のクラス名は末尾を `Data` にする（例: `KeyboardLayoutData`）。アセット名もクラス名と同じにする。ScriptableObject 以外のクラスには `Data` を付けない
  - 同じクラスのアセットを複数作るときは `クラス名_識別名` にする（例: `ThemeData_Default`）
- 実行中に変わる値を ScriptableObject に持たせるときは、中身を Core の普通のクラスにして `[NonSerialized]` で持つ（値がアセットに書き込まれたり、Play をまたいで残ったりしないようにするため。例: `UserProfileData`）
- Assembly Definition は必要になってから分ける
  - Core だけは、テストから参照するために `<ルート namespace>.Core` の asmdef に分け、Unity の API を使えない設定（No Engine References）にする。それ以外は Assembly-CSharp のまま
- コメントは「なぜそうしたか」だけを書く
