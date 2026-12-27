# PROJECT_MAP

> 作業用の全体把握用設計書（コミット対象外）。正は常に実コード。

## 目的別の参照先

| やりたいこと | 開くファイル（行範囲） | 関連箇所 |
|---|---|---|
| プロジェクト概要の確認 | `README.md:1-4` | `setup_v7_6.bat:1-8` |
| 管理者昇格・起動フロー・バージョン設定 | `setup_v7_6.bat:1-67` | `SETUP_VERSION=7.6`, `SETUP_REPO` |
| 自動更新ロジック（GitHub Releases） | `setup_v7_6.bat:68-118` | `setup_v7_6.bat:1933-1981`（ターミナル起動時の更新確認） |
| コンパイラ・JDK 導入・PATH 追加 | `setup_v7_6.bat:191-343` | `Install-CToolchain` (L272), `Install-Java` (L320) |
| VS Code 設定・拡張・フォーマット・スニペット | `setup_v7_6.bat:344-533` | `$settingsJson` (L432), `$extensionsJson` (L461), `$clangFormat` (L471) |
| ビルドバッチ（`build.bat`） | `setup_v7_6.bat:534-621` | `build` コマンド (`setup_v7_6.bat:670`) |
| プロジェクト用 PowerShell コマンド（`tools\env.ps1`） | `setup_v7_6.bat:622-1981` | 下表のサブセクション参照 |
| SSH/SCP 転送（`up` / `upall`） | `setup_v7_6.bat:806-1160` | `up` (L1039), `upall` (L1096), `up_config.txt` 生成 (L2340付近) |
| AIS 提出・専用接続（`submit` / `aisnew`） | `setup_v7_6.bat:1173-1350`, `L1626-1725` | `tools\kutup.config` 生成 (`$projectTypes['ais']`) |
| 自動テスト（`test` コマンド / `.test` 形式） | `setup_v7_6.bat:1440-1500`付近 | テンプレート生成は直前の `Get-ProjectEnvTestTemplateText` |
| コマンド種別・モード切替・`help` | `setup_v7_6.bat:1500-1932` | `Initialize-ProjectEnvMode` (L1783), `help` (L1920) |
| PowerShell プロファイル自動ローダー | `setup_v7_6.bat:1982-2115` | `tools\install-profile.ps1` |
| セットアップ種別定義（`ais` / `atc`） | `setup_v7_6.bat:2116-2190` | `$projectTypes` (L2119) |
| 不要ファイル掃除（ごみ箱移動） | `setup_v7_6.bat:2207-2241` | `Remove-Leftovers` (L2207) |
| セットアップ実行メイン処理 | `setup_v7_6.bat:2242-2436` | 全生成物の書き出し・プロファイル登録 |

## 概要と技術スタック

- **目的**: C / C++ / Java の授業・競技プログラミング（AtCoder）用 Windows 開発環境を自動構築する単一ファイルバッチ。
- **言語・実行環境**:
  - Windows バッチ（CMD, UTF-8 / `chcp 65001`）
  - PowerShell（Windows PowerShell 5.1 必須、PowerShell 7 があればプロファイル登録も対応）
  - 対象ツールチェーン: MSYS2 (UCRT64) の `gcc` / `g++`、Adoptium JDK 25 (`javac` / `java`)、VS Code + `clang-format`、Windows OpenSSH (`ssh` / `scp`)
- **外部リポジトリ**: `Lenuar011/Automated_Dev_Kit`（GitHub Releases API で自動更新を確認）

## ディレクトリ構成と責務

```text
Automated_Dev_Kit/
├── README.md         # プロジェクトの簡潔な説明（4行）
└── setup_v7_6.bat    # 全機能を含む単一ファイル（CMD + 自動更新PS + 本体PS）
```

> テストディレクトリ、ビルド設定、依存管理ファイル（`pyproject.toml` / `package.json` 等）は存在しない。

## 主要モジュール（`setup_v7_6.bat` 内の構成）

単一ファイル内に3つの層が埋め込まれている。

1. **CMD ランチャー層（L1-L67）**: 管理者権限への UAC 昇格、自動更新スクリプト呼び出し、バージョン切替、本体 PowerShell セクションの起動。
2. **`#<UPDATER>` 層（L68-L118）**: GitHub Releases API から最新版 `setup*.bat` を取得し、SHA-256 検証・形式検証・`SETUP_VERSION` 比較後に置換フラグを立てる。失敗時は警告して続行。
3. **`#<POWERSHELL>` 層（L119-L2436）**:
   - **セットアップ補助**: `Write-ManagedFile` (L134), `Test-PowerShellSyntax` (L165), `Add-UserPath` (L191), `Install-CToolchain` (L272), `Install-Java` (L320), `Add-Snippet` (L344), `Read-Choice` (L408), `Invoke-Step` (L418), `Remove-Leftovers` (L2207)
   - **生成テンプレート**:
     - `.vscode\settings.json` (`$settingsJson`, L432) — Code Runner 設定と `clang-format` 既定フォーマッタ
     - `.vscode\extensions.json` (`$extensionsJson`, L461) — 推奨拡張 3 種（`code-runner`, `cpptools`, `clang-format`）
     - `.clang-format` (`$clangFormat`, L471) — LLVM ベース、タブインデント・幅4・列上限100
     - `build.bat` (`$buildBat`, L534) — `.c` / `.cpp` / `.java` のコンパイル・実行
     - `tools\env.ps1` (`$envScript`, L622) — 共通コマンド（`help`, `touch`, `build`, `test`, `delbuild`, `up`, `upall`）とモード別コマンド（`ais`: `aisnew`, `submit` / `atc`: `atcnew`）
     - `tools\install-profile.ps1` (`$profileInstaller`, L1982) — `$PROFILE` に親ディレクトリ遡り型の `prompt` ローダーを登録
   - **種別定義・本処理**: `$projectTypes` (L2119) と本処理 (L2242-L2436)

## エントリポイントとデータフロー

1. ユーザーが `setup_v7_6.bat` を実行。
2. 管理者権限がなければ自身を `RunAs` で再起動（L10-L15）。
3. `#<UPDATER>` を `ScriptBlock` として実行。更新があれば `setup_update.tmp` を新ファイル名へ移動して制御を引き渡し、旧版を削除。
4. `#<POWERSHELL>` を `ScriptBlock` として実行（引数 `-Root`）。
   - `tools\mode.config` から前回の `LANG` / `PROJECT` を読み込み（自動更新時は引き継ぎ、通常時は対話選択）。
   - 選択に応じて MSYS2 / JDK を確認・導入し、`clang-format.exe` を探索。
   - 生成物の JSON / PowerShell 構文チェック後、`Write-ManagedFile` で書き出し。
   - `up_config.txt` と `tools\kutup.config`（`ais` 時）は既存を保護して未作成時のみテンプレート生成。
   - 種別変更時は対象外設定ファイルを `.disabled` に退避（再選択時は復元）。
   - VS Code スニペット（`cpp.json`, `c.json`）をコメント維持で追記。
   - `tools\install-profile.ps1` を PowerShell 7（あれば）と Windows PowerShell で実行。
   - 再セットアップかつエラーなしの場合のみ、管理対象とソースフォルダ（`^\d{1,3}$` / `^ABC\d{3}$`）以外をごみ箱へ移動。
5. 以後、対象フォルダ配下で新しい PowerShell を開くと、`prompt` フック経由で `tools\env.ps1` が自動読み込みされ、`mode.config` に応じたコマンドが有効化される。

## 実行・テスト・ビルドのコマンド

- **実行（セットアップ）**: `setup_v7_6.bat` をダブルクリックまたは実行（未確認・管理者権限と環境変更を伴うため未実行）。
- **ビルド**: なし（バッチ / PowerShell の単一スクリプト）。
- **自動テスト**: リポジトリ内にテストスイートはなし（生成されるユーザー向け `test` コマンドのみ実装あり）。
- **構文確認の仕組み**: セットアップ実行時に生成する `tools\env.ps1` と `tools\install-profile.ps1` に対し、`Parser::ParseInput` による構文チェック（L165）と JSON の `ConvertFrom-Json` チェックを行う。

## 確認時に見られた補足事項

- 生成メッセージやコメントの一部に旧名 `setup_v7.bat` の表記が残っている（`setup_v7_6.bat` とは不一致）。
- `$cppSnippet` のスニペット名に `"AtCoder Tempmlate"` の綴りゆれがある。
- `tools\kutup.config` と `up_config.txt` には平文 `PASSWORD=` 欄がある（本リポジトリには含まれず、セットアップ実行時に生成される）。
