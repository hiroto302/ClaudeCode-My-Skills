# Unity Editor × Claude Code 連携セットアップ手順

Claude Code から Unity Editor を操作できるようにする手順。
連携すると、Claude Code から次のことができるようになる。
- シーンや GameObject の確認・編集
- Console の読み取り
- Play モードの操作
- スクリーンショットの取得

## 概要

| 要素 | 役割 |
|---|---|
| **Unity CLI**(`unity` コマンド) | Unity 公式のコマンドラインツール。Claude Code が使う MCP サーバーもこれに含まれる |
| **Unity Pipeline パッケージ**(`com.unity.pipeline`) | Editor の中で動き、CLI からの操作を受け付ける(localhost) |
| **Claude Code の MCP 登録とスキル** | Claude Code が Unity CLI を使えるようにする設定(`unity-editor-mcp` / `unity-cli`) |

> AI Assistant パッケージ(`com.unity.ai.assistant`)は入れていない。その中の「Unity MCP Server」は非推奨(deprecated)で、Unity CLI での連携には Pipeline パッケージだけあればよいため。

## リポジトリに含まれるもの / PC ごとに必要な作業

| 項目 | 共有方法 |
|---|---|
| `com.unity.pipeline` | `Packages/manifest.json` に入っている。**クローンして Unity で開けば自動で入る** |
| Unity CLI 本体 | **PC ごとにインストールが必要** |
| `unity auth login` | **PC ごとに必要** |
| Claude Code の MCP 登録とスキル | **PC ごとに必要**(ユーザーのホームディレクトリに保存され、全プロジェクトで共通) |

## 前提条件

- Unity {{UNITY_VERSION}}
- Claude Code がインストール済みであること
- Unity アカウント
- OS: macOS 14 以降 / Windows 10 21H1 以降

---

## macOS の手順(ターミナル)

```bash
# 1. Unity CLI をインストールする(Homebrew を使わない場合: curl -fsSL https://unity.com/install.sh | bash)
brew install --cask unity-cli
# ターミナルを開き直してから
unity --version

# 2. サインインする(先に Unity Editor でこのプロジェクトを開いておく)
cd <このリポジトリのパス>
unity auth login
unity pipeline list

# 3. Claude Code に登録する
unity mcp configure claude-code
unity skill install claude-code
```

## Windows の手順(PowerShell)

```powershell
# 1. Unity CLI をインストールする(winget を使わない場合: irm https://unity.com/install.ps1 | iex)
winget install Unity.CLI
# PowerShell を開き直してから
unity --version

# 2. サインインする(先に Unity Editor でこのプロジェクトを開いておく)
cd <このリポジトリのパス>
unity auth login
unity pipeline list

# 3. Claude Code に登録する
unity mcp configure claude-code
unity skill install claude-code
```

- `unity mcp configure claude-code`: Claude Code に `unity-editor-mcp` という MCP サーバーを登録する
- `unity skill install claude-code`: `~/.claude/skills/unity-cli`(Windows は `%USERPROFILE%\.claude\skills\unity-cli`)にスキルを入れる

---

## 動作確認

1. Unity Editor でこのプロジェクトを開いた状態で、**Claude Code を起動し直す**(MCP は起動したときに読み込まれる)
2. `unity pipeline list` で、`Pipeline` と `Server Reachable` が `true` になっていることを確認する
3. `claude mcp list` で、`unity-editor-mcp` が `✔ Connected` になっていることを確認する
4. Claude Code に「メインのシーンのヒエラルキーを教えて」「Unity のコンソールのエラーをまとめて」などと話しかけ、実際に動くか試す

## 注意点 / トラブルシューティング

- **`unity mcp configure claude` は使わない。** `claude` は Claude Desktop 向けの指定。Claude Code 向けは **`claude-code`**
- **Unity Editor が起動していないと接続できない。** 先に Editor でプロジェクトを開いておく
- **Pipeline パッケージを入れた直後に接続できない(`STATUS_PIPELINE_LOAD_PENDING`)場合:** Unity Editor のウィンドウに切り替えて、再コンパイルが終わるのを待つ。Editor はウィンドウが前面に来たときに manifest の変更を読み込む
- **コンパイルエラーがあると接続できない。** Editor が Safe Mode で起動すると、Pipeline パッケージが読み込まれない。`unity pipeline list` で状態を確認し、エラーを直してから Unity を再起動する
- **`unity` コマンドが見つからない場合:** ターミナルを開き直す。それでも見つからなければ、インストール先が PATH に入っているか確認する
- **複数の Editor を同時に開いている場合:** `--project-path <パス>` で対象のプロジェクトを指定する
- **Unity CLI の更新:** `brew upgrade unity-cli` / `winget upgrade Unity.CLI`(スクリプトで入れた場合は `unity self-update`)
- Unity CLI と Pipeline パッケージは、どちらも **experimental(実験的な機能)**。今後のバージョンでコマンドが変わる可能性がある

## 参考リンク

- [Use the Unity CLI(インストール)](https://docs.unity.com/en-us/unity-cli/use-unity-cli)
- [Install the Unity Pipeline package](https://docs.unity.com/en-us/unity-cli/unity-pipeline/unity-pipeline-package)
- [Replace MCP Server with Unity CLI](https://docs.unity.com/en-us/unity-cli/replace-mcp-server-unity-cli)
