# {{PRODUCT_NAME}}

このファイルには、このプロダクト固有の情報だけを書く。
どの Unity プロダクトでも使う共通ルール（実装方針・設計・コーディング規約・Unity の注意・作業の進め方・ライブラリの使い方）は `.claude/rules/` にあり、自動で読み込まれる。
`.claude/rules/` と `Docs/` の汎用の文書（Testing・Unity-ClaudeCode-Setup など）は、グローバル Skill `unity-init` のテンプレートから生成したもの。共通ルールを直すときはテンプレート側を直し、`/unity-init update` でこのリポジトリに反映する（このリポジトリ側だけ直すと、次の update で上書きされる）。

## プロダクト概要
{{#!personal}}
- TODO: 何をするコンテンツか（入力 → 選択 → 出力の流れ）を 1〜2 行で書く
- TODO: 画面サイズと向き、UI の方式（例: 1080×1920 の縦画面、2D の uGUI のみ）
- 画面遷移と各画面の仕様は `Docs/ProductOverview.md`。仕様が変わったら必ず更新する
{{/!personal}}
{{#personal}}
- TODO: 何を作る・試すプロダクトかを 1〜2 行で書く
- TODO: 動かす端末、画面の向き、UI の方式（例: Android の縦画面。3D のシーンに uGUI を重ねる）
{{/personal}}

## 技術スタック
- Unity {{UNITY_VERSION}} / uGUI / Input System
{{#r3}}
- R3（本体は NuGetForUnity、Unity 拡張の R3.Unity は UPM の git パッケージで導入）
  - `Assets/Packages/` の DLL はコミットしない。`Assets/packages.config` から自動で復元される
{{/r3}}
{{#unitask}}
- UniTask（UPM の git パッケージで導入）
{{/unitask}}
{{#dotween}}
- DOTween Pro（Asset Store。自動で復元されないので `Assets/Plugins/Demigiant/` はコミットする）
{{/dotween}}

## このプロダクトの決めごと
- ルート namespace は `{{ROOT_NAMESPACE}}`（例: `{{ROOT_NAMESPACE}}.Core`、`{{ROOT_NAMESPACE}}.View`）
- TODO: プロダクト固有の決めごと（外部機器、ほかのプロダクトへ持ち出す部品とその namespace など）

## Docs
| ファイル | 内容 |
|---|---|
{{#!personal}}
| `Docs/ProductOverview.md` | 画面遷移と各画面の仕様（TODO: 作る） |
| `Docs/Operations.md` | 操作ガイド（開発用のキー・設定画面）。キーや設定項目を足したら更新する（TODO: 作る） |
{{/!personal}}
{{#personal}}
| `Docs/Operations.md` | 操作ガイド（開発用のキー・実機で動かす手順）。キーや設定項目を足したら更新する（TODO: 作る） |
{{/personal}}
| `Docs/Specs/` | 機能ごとの詳しい仕様（テストの確認項目） |
| `Docs/Testing.md` | EditMode テストの構成・書き方・実行方法 |
{{#test-sheet}}
| `Docs/TestSheet.md` | 社内のテスト成果物シート（xlsx）を `Docs/Test/TestCases.yaml` から書き出す手順 |
{{/test-sheet}}
| `Docs/Libraries.md` | ライブラリの導入手順 |
| `Docs/Unity-ClaudeCode-Setup.md` | Unity Editor と Claude Code の連携セットアップ |
