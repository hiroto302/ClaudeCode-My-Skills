# ライブラリ導入ガイド

このプロダクトで使っている外部ライブラリと、その導入手順をまとめる。
ライブラリを追加・更新したら、このファイルも必ず更新すること（末尾のテンプレートを使う）。

## 一覧

| ライブラリ | バージョン | 用途 | 導入方法 | 公式 |
|---|---|---|---|---|
{{#r3}}
| NuGetForUnity | v4.5.0 | NuGet パッケージを Unity に導入する | UPM（git URL） | [GitHub](https://github.com/GlitchEnzo/NuGetForUnity) |
| R3 | 1.3.1 | リアクティブプログラミング（UniRx の後継） | 本体: NuGet ／ Unity 拡張: UPM（git URL） | [GitHub](https://github.com/Cysharp/R3) |
{{/r3}}
{{#unitask}}
| UniTask | 2.5.12 | 非同期処理（async / await） | UPM（git URL） | [GitHub](https://github.com/Cysharp/UniTask) |
{{/unitask}}
| Unity Pipeline（`com.unity.pipeline`） | 0.8.0-exp.1（experimental） | Claude Code から Unity Editor を操作する（Unity CLI 連携） | `unity pipeline install` | [手順書](Unity-ClaudeCode-Setup.md) |
{{#dotween}}
| DOTween Pro | 1.3.030 | Tween アニメーション（UI などの演出） | Asset Store（有料）。リポジトリにコミット済み | [公式](https://dotween.demigiant.com/) |
{{/dotween}}
{{#recorder}}
| Unity Recorder（`com.unity.recorder`） | 5.1.7 | Game ビューを動画で書き出す（デザイナーへの共有用。Editor 専用） | UPM（Unity Registry） | [マニュアル](https://docs.unity3d.com/Packages/com.unity.recorder@5.1/manual/index.html) |
{{/recorder}}

## クローンした人向けの初回セットアップ

1. リポジトリをクローンし、**Unity {{UNITY_VERSION}}** でプロジェクトを開く
2. 次が自動で解決される
   - UPM パッケージ: `Packages/manifest.json` に書かれた git パッケージ
{{#r3}}
   - NuGet パッケージ: NuGetForUnity が `Assets/packages.config` を読み、`Assets/Packages/` に DLL を復元する
3. 開いた直後に R3 のコンパイルエラーが出たときは、メニューの **NuGet → Restore Packages** を実行する
{{/r3}}

{{#r3}}
> `Assets/Packages/`（NuGet の DLL）は `.gitignore` で除外しているので、リポジトリには含まれない。
{{/r3}}
{{#dotween}}
> DOTween Pro と TMP Essential Resources は、リポジトリにコミットしてあるので追加の作業は要らない。
{{/dotween}}

---

{{#r3}}
## NuGetForUnity

- **バージョン**: v4.5.0
- **用途**: Unity の Package Manager では扱えない NuGet パッケージ（R3 本体など）を導入する
- **導入方法**: `Packages/manifest.json` に次の行を追加する（Package Manager の「Add package from git URL...」でも可）
  ```json
  "com.github-glitchenzo.nugetforunity": "https://github.com/GlitchEnzo/NuGetForUnity.git?path=/src/NuGetForUnity#v4.5.0"
  ```
- **作られるファイル**

  | パス | 内容 | Git |
  |---|---|---|
  | `Assets/NuGet.config` | パッケージの取得元や保存先の設定 | コミットする |
  | `Assets/packages.config` | 導入済みパッケージの一覧（依存パッケージも含む） | コミットする |
  | `Assets/Packages/` | ダウンロードした DLL | **コミットしない**（自動で復元される） |

- **使い方**: メニューの **NuGet → Manage NuGet Packages** から検索・インストール・アンインストールを行う
- **アップデート**: manifest.json の `#v4.5.0` を新しいタグに書き換える

## R3

- **バージョン**: 1.3.1
- **用途**: リアクティブプログラミング。状態の変化を通知したり、イベントを組み合わせたりする（使い方のルールは `.claude/rules/libraries/r3.md`）
- **前提**: NuGetForUnity が入っていること
- **導入方法**: R3 は2つに分かれて配布されているので、次の2段階で入れる
  1. **R3.Unity（Unity 向けの拡張）を UPM で入れる**: `Packages/manifest.json` に次の行を追加する
     ```json
     "com.cysharp.r3": "https://github.com/Cysharp/R3.git?path=src/R3.Unity/Assets/R3.Unity#1.3.1"
     ```
  2. **R3 本体を NuGet で入れる**: メニューの **NuGet → Manage NuGet Packages** で「R3」を検索し、作者が Cysharp のものを Install する
     - 次の依存パッケージも自動で入る（`Assets/packages.config` に記録される）
       - Microsoft.Bcl.AsyncInterfaces 6.0.0
       - Microsoft.Bcl.TimeProvider 8.0.0
       - System.ComponentModel.Annotations 5.0.0
       - System.Runtime.CompilerServices.Unsafe 6.0.0
       - System.Threading.Channels 8.0.0
- **動作確認**
  - （任意）`Subject<Unit>` を 1 つ持つ MonoBehaviour を作り、キーを押すたびに Console のカウントが増えることを確認する
  - Play 中に **Window → Observable Tracker** を開くと、購読中の Observable が一覧で見られる
- **ハマりどころ**
  - 手順1が終わってから手順2が終わるまでの間は、R3.Unity が `Subject<>` などを見つけられず、大量のコンパイルエラー（CS0246）が出る。手順2で R3 本体を入れれば消える
  - バージョンの競合エラーが出た場合は、**Project Settings → Player → Other Settings → Assembly Version Validation** をオフにする
- **アップデート**: manifest.json の `#1.3.1` と、NuGet 側の R3 のバージョンを**必ずそろえて**上げる

{{/r3}}
{{#unitask}}
## UniTask

- **バージョン**: 2.5.12
- **用途**: 非同期処理を async / await で書く（使い方のルールは `.claude/rules/libraries/unitask.md`）
- **導入方法**: `Packages/manifest.json` に次の行を追加する（Package Manager の「Add package from git URL...」でも可）
  ```json
  "com.cysharp.unitask": "https://github.com/Cysharp/UniTask.git?path=src/UniTask/Assets/Plugins/UniTask#2.5.12"
  ```
- **動作確認**
  - （任意）`await UniTask.Delay(1000, cancellationToken: destroyCancellationToken)` のあとに Console へ出力する MonoBehaviour を作り、Play して 1 秒後に出ることを確認する
  - Play 中に **Window → UniTask Tracker** を開くと、動いている UniTask が一覧で見られる
- **ハマりどころ**
  - asmdef を切ったフォルダから使うときは、その asmdef の `references` に `UniTask` を足す
- **アップデート**: manifest.json の `#2.5.12` を新しいタグに書き換える

{{/unitask}}
{{#dotween}}
## DOTween Pro

- **バージョン**: 1.3.030（`DOTween.Version`）
- **用途**: Tween アニメーション（UI の表示演出など）。TextMeshPro の拡張（`DOText` など）も使う（使い方のルールは `.claude/rules/libraries/dotween.md`）
- **導入方法**
  1. Package Manager → **My Assets** から DOTween Pro をダウンロードしてインポートする
  2. 自動で開く **DOTween Utility Panel**（開かない場合は Tools → Demigiant → DOTween Utility Panel）で **Setup DOTween...** を押す
  3. モジュールを選んで **Apply** を押す
     - Unity: Audio / Physics / Physics2D / Sprites / UI は初期値のまま有効。UI Toolkit は使わないので無効
     - DOTween Pro: **TextMesh Pro** を有効にする（Unity 6 では TextMeshPro が uGUI に含まれているので、パッケージの追加は不要）
     - それ以外（DeAudio / DeUnityExtended / 2D Toolkit / Easy Performant Outline）は、対応するアセットがないので無効のまま
  4. **File → Save Project** を実行し、define シンボル（`DOTWEEN;DOTWEEN_TEXTMESHPRO`）を `ProjectSettings.asset` に書き込む
  5. TMP Essential Resources がまだなければ、**Window → TextMeshPro → Import TMP Essential Resources** でインポートする（`Assets/TextMesh Pro/` ができる）
  6. `Assets/Plugins/Demigiant/DOTweenPro Examples/` は不要なので削除する
- **コミットするもの**（Asset Store のアセットは自動で復元されないので、リポジトリに含める）

  | パス | 内容 |
  |---|---|
  | `Assets/Plugins/Demigiant/` | DOTween / DOTween Pro / DemiLib 本体 |
  | `Assets/Resources/DOTweenSettings.asset` | DOTween の設定 |
  | `Assets/TextMesh Pro/` | TMP のデフォルトフォントやシェーダー |
  | `ProjectSettings/ProjectSettings.asset` | define シンボル |

- **動作確認**: （任意）TMP のテキストに `DOText` と `DOScale` をつないだ簡単なサンプルを Play し、文字が 1 文字ずつ出てから拡大することを確認する
- **ハマりどころ**
  - Setup の直後は、define シンボルが Editor の中で有効になっているだけで、ファイルにはまだ書き込まれていない。Save Project せずにコミットすると、他の PC で TMP の拡張が無効になる
  - 導入作業のあと、Play や再コンパイルのたびに Console に `MissingReferenceException (GameObjectInspector)` と `SerializedObjectNotCreatableException` が出ることがある
    - 原因: Inspector の内部オブジェクト（`GameObjectInspector` / `TransformInspector`）が、表示していた GameObject を失ったまま Editor 内に残ってしまう。この内部オブジェクトは、スクリプトを読み込み直すたびに初期化に失敗する
    - 影響: 動作やビルドには影響しない
    - 対処: **Unity Editor を再起動する**。内部オブジェクトはメモリ上にしかないので、再起動で消える
- **アップデート**: Asset Store から再インポートしたあと、Setup DOTween をやり直し、Examples を削除する

{{/dotween}}
{{#recorder}}
## Unity Recorder

- **バージョン**: 5.1.7
- **用途**: Play 中の Game ビューを MP4 などで書き出し、デザイナーに動きを共有する。Editor 専用のパッケージなので、ビルドには含まれない
- **導入方法**: Package Manager の Unity Registry で「Recorder」を Install する（`Packages/manifest.json` に `"com.unity.recorder": "5.1.7"` が入る）
- **使い方**
  1. Game ビューの解像度をプロダクトの画面サイズにしておく
  2. **Window → General → Recorder → Recorder Window** を開き、**Add Recorder → Movie** を追加する
     - Input: **Game View** / Output Resolution: **Match Window Size**
     - Media File Format: **MP4**（H.264）
  3. Recording Mode を **Manual** にし、Playback を **Constant**・Target FPS を **30** にする（ファイルが軽くなり、コマ落ちもしない）
  4. **START RECORDING** を押すと Play が始まって録画される。**STOP RECORDING** か Play の停止で終わる（Mac では **⌘ + F10** でも開始／停止できる）
  5. 動画はプロジェクト直下の `Recordings/` に出力される
- **ハマりどころ**
  - `Recordings/` は `.gitignore` で除外している。動画はコミットせず、Slack などで直接渡す
  - MP4 の H.264 は縦横が偶数のサイズでないと書き出せない。Game ビューを Free Aspect にしないこと
- **アップデート**: Package Manager で Update を押す。更新したらこのファイルのバージョンも書き換える

{{/recorder}}
---

## 追加するときのテンプレート

```markdown
## ライブラリ名

- **バージョン**:
- **用途**:
- **前提**: （依存するライブラリがあれば）
- **導入方法**: （manifest.json に追加する行 / NuGet / .unitypackage など）
- **動作確認**:
- **ハマりどころ**:
- **アップデート**:
```

一覧表への追記も忘れないこと。
