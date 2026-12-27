# 目的
`setup_v7_6.bat` に潜む「バグになりうる箇所」を、仕様を壊さず最小差分で修正し、静的検証および単体再現チェックで安全性を確認する。

# 完了条件
- 下記手順の承認済みステップがすべて完了していること。
- 修正後、`setup_v7_6.bat` の `#<UPDATER>` / `#<POWERSHELL>` および埋め込みスクリプト（`env.ps1`, `install-profile.ps1`）の PowerShell 構文エラーが 0 件、JSON テンプレートが正常にパースできること。
- 再現確認したエッジケース（`askpass` の `=` 始まり・先頭空白、`up` ルートパス、`Test-ProjectEnvUpdate` プレリリース文字列、`test` の `java.exe` 未導入・タイムアウト等）が意図通り動作すること。
- 変更内容・検証結果・未検証項目（管理者権限でのフル実行、実サーバー SSH/SCP 等）が明示されていること。

# やらないこと
- 全体の構造変更・モジュール分割・大規模リファクタリング。
- 既存ユーザーの `cpp.json` に二重追記を起こす `"AtCoder Tempmlate"` キー名の変更。
- `setup_v7_6.bat` の実際のフル実行（MSYS2/JDK 導入・`$PROFILE` 変更・ごみ箱移動を伴うため）。
- `PROJECT_MAP.md` / `WORK_PLAN.md` のコミット。

# 参照ファイル
| パス | 読む理由 | 変更 |
|---|---|---|
| `PROJECT_MAP.md` | 全体構成・目的別参照先の確認 | 変更なし |
| `setup_v7_6.bat` | バグ修正対象の単一本体スクリプト | 変更あり |

# 調査で見つかった潜在バグ一覧（すべて実コード・再現確認済み）

| 優先度 | 箇所（`setup_v7_6.bat`） | 現象・リスク | 再現状況 |
|---|---|---|---|
| 高 | `New-ProjectEnvPasswordAuth` (L875付近) | `SSH_ASKPASS` 用 bat が `<nul set /p "=!PROJENV_PW!"` のため、`=` 始まりパスワードで構文エラー・空出力、先頭空白が欠落 | 再現済み |
| 高 | `Invoke-ProjectEnvCapture` (L1426付近) | `StandardInput.BaseStream.WriteAsync().Wait($TimeoutMs)` の戻り値を見ず `Close()` するため、タイムアウト時に詰まる・例外で隠れる恐れ | コード確認済み |
| 中 | `test` (L1482付近) | `javac.exe` は存在確認しているが `java.exe` が未確認のため、未導入時に `$null.Source` で分かりにくいエラー | コード確認済み |
| 中 | `up` (L1077付近) | `Path.GetDirectoryName($full)` が `$null`（ドライブルート指定等）になり、`TrimEnd('\')` で NullReferenceException | コード確認済み |
| 中 | `Test-ProjectEnvUpdate` (L1953-1959) | `v7.7-beta` 等のプレリリースや 5 桁バージョンで `[version]` キャスト例外（catch で黙殺）。`#<UPDATER>` の検証と不一致 | 再現済み |
| 中 | `Get-ProjectEnvUpConfig` (L906) | `PASSWORD` を `.Trim()` しており前後空白が欠落（`kutup.config` の `TrimEnd` と不一致。注: 生成コメントには「前後の空白は無視」と記載あり） | 再現済み |
| 低 | `test` (L1464) | `$_.Out.Trim()` で絞っているため、空出力を期待するテストケースが黙って除外される（既定テンプレート末尾の空ケース除外との兼ね合い要確認） | コード確認済み |
| 低 | `Add-Snippet` (L358) | キー重複判定が JSON 全体トークン一致のため、値に同名文字列があると追記をスキップする可能性 | コード確認済み |
| 低 | `Remove-Leftovers` (L2207-2241) | `keep['']` に `README.md` / `PROJECT_MAP.md` / `WORK_PLAN.md` がないため、リポジトリ直下で再セットアップするとごみ箱へ移動される | コード確認済み |
| 参考 | L122, 313, 472, 623, 693, 893, 1153, 1983, 2098, 2311 | メッセージ・コメント内の旧名 `setup_v7.bat` の表記残り（動作影響なし） | 確認済み |

# 手順

## ステップ1: 高リスク箇所の修正（`askpass`・標準入力タイムアウト）  [未着手]
- やること:
  - `New-ProjectEnvPasswordAuth` (L875付近): `set /p` を使わず、`=` 始まり・先頭空白（および必要に応じて `"`）を壊さずに標準出力へそのまま書く方式へ変更し、理由を日本語コメントで残す。
    - 案: `.bat` から `powershell.exe -NoLogo -NoProfile -Command "[Console]::Out.Write($env:PROJENV_PW)"` を呼び出す（Windows 標準環境で追加依存なし）。
  - `Invoke-ProjectEnvCapture` (L1426付近): `WriteAsync().Wait($TimeoutMs)` が `$false` のときは `Close()` を避け、タイムアウトフラグ付きで安全にプロセス終了させる。
- 確認方法と期待結果:
  - 切り出した `askpass` に `=abc` / ` abc` / `abc ` / `a!b%c` / `a&b` / `p"ss` を渡して完全一致することを確認。
  - `Invoke-ProjectEnvCapture` 相当を通常入力・大容量入力タイムアウトで検証し、停止や未ハンドル例外なく戻ることを確認。
  - 埋め込み `env.ps1` と `#<POWERSHELL>` の構文エラーが 0 件であること。

## ステップ2: 中リスク箇所の修正（`test`・`up`・更新確認）  [未着手]
- やること:
  - `test` (L1482付近): `java.exe` の存在確認を追加し、未導入時は明確なエラーメッセージを出す。
  - `up` (L1077付近): `GetDirectoryName($full)` が `$null` / 空のときのガードを追加する。
  - `Test-ProjectEnvUpdate` (L1953-1959): `#<UPDATER>` と同じ `^\d+(\.\d+){0,3}$` 形式チェックを追加し、非標準タグ（`v7.7-beta` 等）を安全にスキップする。
- 確認方法と期待結果:
  - 構文チェック（PowerShell 5.1 パーサ）でエラー 0 件。
  - 切り出した関数・ロジックで `v7.7-beta` / `v7.7` / `v7.6.1`、ルートパス指定、`java.exe` 不在時のエラー経路を確認。

## ステップ3: 仕様判断が必要な箇所の調整（承認内容のみ実施）  [未着手]
- やること（承認時に採否を決定）:
  - (A) `Get-ProjectEnvUpConfig` (L906) の `PASSWORD` を `TrimEnd("`r", "`n")` に統一するか（`up_config.txt` コメントの「前後の空白は無視」と合わせて更新）。
  - (B) `test` (L1464) の空出力ケース除外をどう扱うか（現状維持 / `=== output ===` があれば空出力も許可し、未記入テンプレートのみ除外）。
  - (C) `Remove-Leftovers` (L2221) の保護リストに `README.md` 等の文書を残すか。
  - (D) メッセージ内の旧名 `setup_v7.bat` 表記を `setup_v7_6.bat`（または動的取得ファイル名）へ統一するか。
  - (E) `Add-Snippet` (L358) の重複判定をトップレベルキー限定にするか。
- 確認方法と期待結果:
  - 採用された項目ごとの最小ユニット検証（PowerShell 実行確認）と、全体の構文・JSON チェックがエラー 0 件であること。

## ステップ4: 最終検証・設計書同期確認  [未着手]
- やること:
  - `git diff --stat` と変更箇所の差分レビュー。
  - `setup_v7_6.bat` 内の `#<UPDATER>` / `#<POWERSHELL>` / 埋め込み `env.ps1` / `install-profile.ps1` の構文チェック、および JSON 2 ファイルの `ConvertFrom-Json` チェックを実行。
  - 構成変更がないため `PROJECT_MAP.md` は必要な補足更新のみ判断。
- 確認方法と期待結果:
  - すべての自動検証コマンドが成功し、未検証項目（管理者権限でのフル実行、実サーバー接続、実 VS Code 上の Code Runner 動作）を区別して報告できること。

# 引き継ぎメモ
- 静的構文チェック（修正前）: `UPDATER` / `POWERSHELL` / `envScript` / `profileInstaller` すべてエラー 0 件、`settingsJson` / `extensionsJson` 正常。
- 修正前の実機再現で、`askpass` の `=abc`（構文エラー+空出力）・` abc`（先頭空白欠落）、`up_config` と `kutup.config` の `PASSWORD` 空白扱いの差、`Test-ProjectEnvUpdate` の `v7.7-beta` キャスト例外を確認済み。
- コード中の「`setup_v7.bat`」表記や `"AtCoder Tempmlate"` 綴りゆれは実害の有無を切り分けて記載済み。

# 履歴
- （なし）
