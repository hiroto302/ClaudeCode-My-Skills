# UniTask の使い方

- 非同期の処理は `async UniTask` / `async UniTask<T>` で書く。コルーチンと `Task` は使わない
- 非同期のメソッドは、最後の引数で `CancellationToken` を受け取り、中で呼ぶ非同期のメソッドにそのまま渡す
- MonoBehaviour から始めるときは `destroyCancellationToken` を渡す（破棄されたあとに続きが動いてエラーになるのを防ぐ）
- 途中でやめたい処理（演出のスキップ、画面の切り替えなど）は、自分で `CancellationTokenSource` を持ち、やめるときに `Cancel()` と `Dispose()` を呼ぶ
- 待たずに投げる処理は `async UniTaskVoid` で書き、呼ぶ側で `.Forget()` を付ける。`async void` は使わない（例外が拾えなくなるため）
- キャンセルは `OperationCanceledException` で伝わる。`catch (Exception)` で握りつぶさない。キャンセルされたかどうかで処理を分けたいときは `.SuppressCancellationThrow()` を使う
- 同じ `UniTask` を 2 回 await しない（例外になる）。結果を何度も使うなら、一度 await して変数に入れる
- 止まっていない処理が残っていないかの確認には **Window → UniTask Tracker** を使う
