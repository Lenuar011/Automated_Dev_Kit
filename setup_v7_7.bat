@echo off
setlocal EnableExtensions
chcp 65001 >nul
set "SETUP_SELF=%~f0"
set "SETUP_ROOT=%~dp0"
rem Auto update settings. SETUP_REPO = owner/repository (empty = no check)
set "SETUP_VERSION=7.7"
set "SETUP_REPO=Lenuar011/Automated_Dev_Kit"

net session >nul 2>&1
if not errorlevel 1 goto :admin
echo Requesting administrator privileges...
powershell.exe -NoLogo -NoProfile -Command "try { Start-Process -FilePath $env:SETUP_SELF -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
if errorlevel 1 goto :noadmin
exit /b 0

:noadmin
echo [ERROR] Elevation was cancelled or failed.
pause
exit /b 1

:admin
cd /d "%~dp0"
echo ========================================
echo   Development environment setup (v%SETUP_VERSION%)
echo ========================================

rem Delete the previous version after switching to this one
set "SETUP_UPDATE="
if not defined SETUP_OLD goto :check_update
rem Started by the auto update: keep the current settings without questions
set "SETUP_UPDATE=1"
if /i not "%SETUP_OLD%"=="%SETUP_SELF%" del /f /q "%SETUP_OLD%" >nul 2>&1
set "SETUP_OLD="

:check_update
rem Exit code 10 = a new version has been downloaded
set "SETUP_FLAG=%TEMP%\setup_update_%RANDOM%%RANDOM%.txt"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SETUP_SELF,[Text.Encoding]::UTF8);$a='#<UPD'+'ATER>';$b='#<POWER'+'SHELL>';$i=$t.LastIndexOf($a);$j=$t.LastIndexOf($b);$global:UpdateCode=0;& ([ScriptBlock]::Create($t.Substring($i+$a.Length,$j-$i-$a.Length)));exit $global:UpdateCode"
if not "%ERRORLEVEL%"=="10" goto :run_setup
set "SETUP_NEWNAME="
set /p SETUP_NEWNAME=<"%SETUP_FLAG%"
del /q "%SETUP_FLAG%" >nul 2>&1
if not defined SETUP_NEWNAME goto :run_setup
echo Switching to the new version...
set "SETUP_OLD=%SETUP_SELF%"
set "SETUP_NEW=%SETUP_ROOT%%SETUP_NEWNAME%"
rem Running a batch file without "call" hands control over to it
move /y "%SETUP_ROOT%setup_update.tmp" "%SETUP_NEW%" >nul && "%SETUP_NEW%"
echo [ERROR] Could not switch to the new version.
set "SETUP_OLD="

:run_setup
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SETUP_SELF,[Text.Encoding]::UTF8);$m='#<POWER'+'SHELL>';$i=$t.LastIndexOf($m);if($i -lt 0){Write-Host '[ERROR] PowerShell section not found';exit 1};$global:SetupExitCode=1;& ([ScriptBlock]::Create($t.Substring($i+$m.Length))) -Root $env:SETUP_ROOT;exit $global:SetupExitCode"
if errorlevel 1 goto :failed
echo.
echo Setup completed.
echo Open a new PowerShell window to use the project commands.
pause
exit /b 0

:failed
echo.
echo [ERROR] Setup finished with errors. Check the messages above.
pause
exit /b 1

#<UPDATER>
# ---------- 自動更新（失敗してもセットアップは続行する） ----------
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $env:SETUP_REPO) { return }

function ConvertTo-SetupVersion([string]$Text) {
    # v7 / v7.1 / v7_1 を 4 桁の [version] にそろえる
    $s = $Text.Trim() -replace '^[vV]', '' -replace '_', '.'
    if ($s -notmatch '^\d+(\.\d+){0,3}$') { throw "バージョン表記を解釈できません: $Text" }
    $p = @($s.Split('.'))
    while ($p.Count -lt 4) { $p += '0' }
    return [version]($p -join '.')
}

$tmp = Join-Path $env:SETUP_ROOT 'setup_update.tmp'
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Write-Host '更新を確認しています...'
    $head = @{ 'User-Agent' = 'setup-updater' }
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$($env:SETUP_REPO)/releases/latest" -Headers $head -TimeoutSec 10
    $current = ConvertTo-SetupVersion $env:SETUP_VERSION
    if ((ConvertTo-SetupVersion $rel.tag_name) -le $current) {
        Write-Host "最新版です (v$($env:SETUP_VERSION))"
        return
    }
    $asset = $rel.assets | Where-Object { $_.name -match '^setup[A-Za-z0-9._-]*\.bat$' } | Select-Object -First 1
    if (-not $asset) { throw 'リリースに setup*.bat が添付されていません。' }
    Write-Host "新しいバージョン $($rel.tag_name) をダウンロードします..."
    Invoke-WebRequest -Uri $asset.browser_download_url -Headers $head -OutFile $tmp -UseBasicParsing -TimeoutSec 60

    if ($asset.digest -like 'sha256:*') {
        $hash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash
        if ($hash -ne $asset.digest.Substring(7)) { throw 'ハッシュ値が一致しません。' }
    }
    $text = [IO.File]::ReadAllText($tmp, [Text.Encoding]::UTF8)
    if (-not $text.StartsWith('@echo off') -or -not $text.Contains('#<POWER' + 'SHELL>')) { throw '取得したファイルが setup のバッチではありません。' }
    # 中身の版も新しいことを確認する（更新の無限ループ防止）
    if ($text -notmatch '(?m)^set "SETUP_VERSION=([^"\r\n]+)"') { throw '取得したファイルに SETUP_VERSION がありません。' }
    if ((ConvertTo-SetupVersion $matches[1]) -le $current) { throw '取得したファイルの SETUP_VERSION が上がっていません。' }
    # 取得したファイルの SETUP_REPO が空欄なら現在の設定を引き継ぐ
    $text = [regex]::Replace($text, '(?m)^set "SETUP_REPO="', { 'set "SETUP_REPO=' + $env:SETUP_REPO + '"' })
    $text = [regex]::Replace($text, '\r?\n', "`r`n")
    [IO.File]::WriteAllText($tmp, $text, (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText($env:SETUP_FLAG, $asset.name + "`r`n", [Text.Encoding]::ASCII)
    $global:UpdateCode = 10
} catch {
    Write-Host "[更新スキップ] $($_.Exception.Message)" -ForegroundColor Yellow
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
}

#<POWERSHELL>
# ======================================================================
#  ここから下は PowerShell のコードです。
#  setup_v7.bat 自身から読み込まれ、ScriptBlock として実行されます。
#  (CMD は上の exit /b 0 で終了するため、ここは CMD に解釈されません)
# ======================================================================
param([string]$Root)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:HadError = $false
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Write-ManagedFile {
    # 生成ファイルを書き出す。既存と内容が同じなら何もしない。
    # 既存と異なる場合はバックアップを取らずに最新仕様で上書きする。
    param(
        [Parameter(Mandatory = $true)][string]$RelPath,
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][bool]$Bom
    )
    $full = Join-Path $Root $RelPath
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
        [void][System.IO.Directory]::CreateDirectory($dir)
    }
    $text = [regex]::Replace($Content, "\r?\n", "`r`n")
    $enc = New-Object System.Text.UTF8Encoding($Bom)
    $newBytes = [byte[]]($enc.GetPreamble() + $enc.GetBytes($text))

    if (Test-Path -LiteralPath $full -PathType Leaf) {
        $oldBytes = [System.IO.File]::ReadAllBytes($full)
        if ([Convert]::ToBase64String($oldBytes) -eq [Convert]::ToBase64String($newBytes)) {
            Write-Host "[変更なし]     $RelPath"
            return
        }
        [System.IO.File]::WriteAllBytes($full, $newBytes)
        Write-Host "[更新しました] $RelPath"
    } else {
        [System.IO.File]::WriteAllBytes($full, $newBytes)
        Write-Host "[作成しました] $RelPath"
    }
}

function Test-PowerShellSyntax {
    param([string]$Text, [string]$Label)
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count -gt 0) {
        throw "$Label の構文チェックに失敗しました: $($errors[0].Message) (行 $($errors[0].Extent.StartLineNumber))"
    }
}

function Find-ClangFormat {
    # clang-format.exe を探す。1) C/C++ 拡張機能に付属のもの 2) PATH 上のもの。見つからなければ $null を返す。
    $extDir = Join-Path $env:USERPROFILE '.vscode\extensions'
    if (Test-Path -LiteralPath $extDir -PathType Container) {
        $dirs = @(Get-ChildItem -LiteralPath $extDir -Directory -Filter 'ms-vscode.cpptools-*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        foreach ($d in $dirs) {
            $exe = Join-Path $d.FullName 'LLVM\bin\clang-format.exe'
            if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }
        }
    }
    $cmd = Get-Command clang-format.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

# ---------- PATH ----------
function Add-UserPath {
    # %VAR% 形式を展開せずに保持したまま、ユーザー PATH の先頭へ追加する
    param([string]$Dir)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        $old = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $parts = @($old.Split(';') | Where-Object { $_ -and ($_.TrimEnd('\') -ne $Dir.TrimEnd('\')) })
        $new = (@($Dir) + $parts) -join ';'
        if ($new -ne $old) {
            $key.SetValue('Path', $new, [Microsoft.Win32.RegistryValueKind]::ExpandString)
            # 環境変数の変更を他のプロセスへ通知する
            [Environment]::SetEnvironmentVariable('SETUP_NOTIFY', '1', 'User')
            [Environment]::SetEnvironmentVariable('SETUP_NOTIFY', $null, 'User')
            Write-Host "[PATH 追加] $Dir"
        }
    } finally { $key.Close() }
    $proc = @($env:PATH.Split(';') | Where-Object { $_ -and ($_.TrimEnd('\') -ne $Dir.TrimEnd('\')) })
    $env:PATH = (@($Dir) + $proc) -join ';'
}

function Find-App {
    param([string]$Name)
    Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
}

# ---------- MSYS2 ----------
function Test-Msys2Root {
    param([string]$Path)
    if (-not $Path) { return $false }
    if (@($Path.Split('\') | Where-Object { $_ -eq 'Git' }).Count) { return $false }
    return ((Test-Path -LiteralPath "$Path\usr\bin\bash.exe") -and (Test-Path -LiteralPath "$Path\usr\bin\pacman.exe"))
}

function Find-Msys2Root {
    foreach ($p in @($env:MSYS2_ROOT, 'C:\msys64', 'C:\tools\msys64', 'C:\tools')) {
        if (Test-Msys2Root $p) { return $p.TrimEnd('\') }
    }
    $skip = @('Git', 'Windows', 'Program Files', 'Program Files (x86)', 'Users', 'ProgramData', '$Recycle.Bin', 'System Volume Information', 'Recovery', 'PerfLogs')
    foreach ($d1 in @(Get-ChildItem -LiteralPath 'C:\' -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $skip -notcontains $_.Name })) {
        if (Test-Msys2Root $d1.FullName) { return $d1.FullName }
        foreach ($d2 in @(Get-ChildItem -LiteralPath $d1.FullName -Directory -ErrorAction SilentlyContinue | Where-Object { $skip -notcontains $_.Name })) {
            if (Test-Msys2Root $d2.FullName) { return $d2.FullName }
        }
    }
    return $null
}

function Install-Msys2 {
    param([string]$Target)
    if (Test-Path -LiteralPath $Target) { throw "$Target は存在しますが MSYS2 として不完全です。中身を確認し、退避してから再実行してください。" }
    $tmp = Join-Path $env:TEMP ('msys2_' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($tmp)
    try {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/msys2/msys2-installer/releases/latest' -Headers @{ 'User-Agent' = 'setup' } -TimeoutSec 30
        $asset = $rel.assets | Where-Object { $_.name -match '^msys2-base-x86_64-.*\.sfx\.exe$' } | Select-Object -First 1
        if (-not $asset) { throw 'MSYS2 の配布ファイルが見つかりません。' }
        $exe = Join-Path $tmp $asset.name
        Write-Host "ダウンロード中: $($asset.name)"
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $exe -UseBasicParsing
        & $exe '-y' "-o$tmp\x" | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "MSYS2 の展開に失敗しました ($LASTEXITCODE)" }
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Target))
        Move-Item -LiteralPath "$tmp\x\msys64" -Destination $Target
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

function Invoke-Pacman {
    # 失敗時は DB を再取得して最大 3 回試す。成功なら $true
    param([string]$Bash, [string]$Command)
    for ($i = 1; $i -le 3; $i++) {
        & $Bash -lc $Command | Out-Host
        if ($LASTEXITCODE -eq 0) { return $true }
        Write-Host "[警告] pacman が失敗しました ($i/3)。パッケージDBを再取得して再試行します。" -ForegroundColor Yellow
        if ($i -lt 3) {
            Start-Sleep -Seconds (10 * $i)
            & $Bash -lc 'rm -f /var/cache/pacman/pkg/*.part; pacman -Syy --noconfirm' | Out-Host
        }
    }
    return $false
}

function Install-CToolchain {
    $root0 = Find-Msys2Root
    $hasCompiler = [bool]((Find-App gcc.exe) -and (Find-App g++.exe))
    if (-not $root0) {
        if ($hasCompiler) {
            $a = 'n'
            if (-not $script:IsUpdate) { $a = Read-Host '既存の gcc/g++ があります。MSYS2 (UCRT64) も導入しますか? (y/N)' }
            if ($a -ne 'y') { Write-Host '[維持] 既存のコンパイラを使用します'; return }
        }
        $root0 = 'C:\msys64'
        Install-Msys2 $root0
    } else {
        Write-Host "[検出] MSYS2: $root0"
    }
    $bash = "$root0\usr\bin\bash.exe"
    $bin = "$root0\ucrt64\bin"
    $ready = (Test-Path -LiteralPath "$bin\gcc.exe") -and (Test-Path -LiteralPath "$bin\g++.exe")
    if ($ready) {
        $a = 'n'
        if (-not $script:IsUpdate) { $a = Read-Host 'MSYS2 とツールチェーンを更新しますか? (Y/n)' }
        if ($a -eq 'n') { Add-UserPath $bin; return }
    }
    $prev = $env:MSYSTEM, $env:CHERE_INVOKING
    try {
        $env:MSYSTEM = 'UCRT64'
        $env:CHERE_INVOKING = '1'
        & $bash -lc 'true' | Out-Host
        if (-not (Get-Process pacman -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath "$root0\var\lib\pacman\db.lck" -Force -ErrorAction SilentlyContinue }
        # 1回目はコア更新でシェルが終了することがあるため、2回実行する
        & $bash -lc 'pacman -Syu --noconfirm' | Out-Host
        $ok = Invoke-Pacman $bash 'pacman -Syu --noconfirm'
        if ($ok) { $ok = Invoke-Pacman $bash 'pacman -S --needed --noconfirm --disable-download-timeout mingw-w64-ucrt-x86_64-toolchain' }
        if (-not $ok) {
            Write-Host '[代替] 最小構成 (gcc のみ。gdb は含みません) を試します。' -ForegroundColor Yellow
            [void](Invoke-Pacman $bash 'pacman -S --needed --noconfirm mingw-w64-ucrt-x86_64-gcc')
        }
    } finally {
        $env:MSYSTEM = $prev[0]
        $env:CHERE_INVOKING = $prev[1]
    }
    if (-not ((Test-Path -LiteralPath "$bin\gcc.exe") -and (Test-Path -LiteralPath "$bin\g++.exe"))) {
        throw 'gcc/g++ を導入できませんでした。ミラーの同期ずれの可能性があります。時間をおいて setup_v7.bat を再実行してください。'
    }
    Add-UserPath $bin
    if (-not $ok) { Write-Host '[注意] 更新またはフルツールチェーンの導入は未完了です。後で再実行してください。' -ForegroundColor Yellow }
}

# ---------- Java ----------
function Install-Java {
    $javac = Find-App javac.exe
    if ($javac -and (Find-App java.exe)) { Write-Host "[検出] JDK: $($javac.Source)"; return }
    $base = Join-Path $env:LOCALAPPDATA 'Programs\Java'
    $found = Get-ChildItem -Path "$base\*\bin\javac.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { Add-UserPath $found.DirectoryName; return }
    $api = 'https://api.adoptium.net/v3/assets/latest/25/hotspot?architecture=x64&image_type=jdk&os=windows&vendor=eclipse'
    $info = @(Invoke-RestMethod -Uri $api -TimeoutSec 30)[0]
    $pkg = $info.binary.package
    if (-not $pkg.link) { throw 'JDK の配布情報を取得できません。' }
    $zip = Join-Path $env:TEMP $pkg.name
    try {
        Write-Host "ダウンロード中: $($pkg.name)"
        Invoke-WebRequest -Uri $pkg.link -OutFile $zip -UseBasicParsing
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $pkg.checksum) { throw 'JDK のチェックサムが一致しません。' }
        [void][IO.Directory]::CreateDirectory($base)
        Expand-Archive -LiteralPath $zip -DestinationPath $base -Force
    } finally { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
    $found = Get-ChildItem -Path "$base\*\bin\javac.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $found) { throw '展開後に javac.exe が見つかりません。' }
    Add-UserPath $found.DirectoryName
}

# ---------- スニペット (コメント付き JSON を壊さずに追記) ----------
function Add-Snippet {
    param([string]$Path, [string]$Name, [string]$Entry)
    $enc = New-Object Text.UTF8Encoding($false)
    $text = ''
    if (Test-Path -LiteralPath $Path) { $text = [IO.File]::ReadAllText($Path) }
    if ([string]::IsNullOrWhiteSpace($text)) {
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
        [IO.File]::WriteAllText($Path, "{`r`n$Entry`r`n}`r`n", $enc)
        Write-Host "[作成] $Path"
        return
    }
    # 文字列とコメントを区別し、コメント以外の最後の 2 文字の位置を調べる
    $m = [regex]::Matches($text, '"(?:\\.|[^"\\])*"|//[^\r\n]*|/\*[\s\S]*?\*/|[^\s"/]|/')
    $sig = @($m | Where-Object { -not ($_.Value.StartsWith('//') -or $_.Value.StartsWith('/*')) })
    if (@($sig | Where-Object { $_.Value -ceq ('"' + $Name + '"') }).Count) { Write-Host "[変更なし] スニペット $Name"; return }
    if ($sig.Count -lt 2 -or $sig[0].Value -ne '{' -or $sig[-1].Value -ne '}') {
        Write-Host "[警告] $Path の形式が想定外のため変更しません。" -ForegroundColor Yellow
        return
    }
    $prev = $sig[-2]
    $out = $text.Insert($sig[-1].Index, "`r`n$Entry`r`n")
    if ($prev.Value -ne '{' -and $prev.Value -ne ',') { $out = $out.Insert($prev.Index + $prev.Length, ',') }
    if (-not (Test-Path -LiteralPath "$Path.bak")) { Copy-Item -LiteralPath $Path -Destination "$Path.bak" }
    [IO.File]::WriteAllText($Path, $out, $enc)
    Write-Host "[追記] スニペット $Name -> $Path"
}

$cppSnippet = @'
	"AtCoder Tempmlate": {
		"prefix": "atc",
		"body": [
			"#include <bits/stdc++.h>",
			"using namespace std;",
			"",
			"using ll = long long;",
			"",
			"int main() {",
			"    ios::sync_with_stdio(false);",
			"    cin.tie(nullptr);",
			"",
			"    $0",
			"",
			"    return 0;",
			"}"
		],
		"description": "AtCoder C++ Template with Common Types"
	}
'@

$cSnippet = @'
	"C Minimal Template": {
		"prefix": "cinit",
		"body": [
			"#include <stdio.h>",
			"",
			"int main(void) {",
			"\t$0",
			"\treturn 0;",
			"}"
		],
		"description": "Minimal C template with stdio.h only"
	}
'@

function Read-Choice {
    param([string]$Prompt, [string[]]$Valid, [string]$Default)
    while ($true) {
        $a = ([string](Read-Host "$Prompt [Enter=$Default]")).Trim()
        if (-not $a) { return $Default }
        if ($Valid -contains $a) { return $a }
        Write-Host '番号で入力してください。'
    }
}

function Invoke-Step {
    # 1 つの項目が失敗しても残りのセットアップは続ける
    param([string]$Name, [scriptblock]$Body)
    Write-Host "`n== $Name =="
    try { & $Body } catch {
        Write-Host "[エラー] ${Name}: $($_.Exception.Message)" -ForegroundColor Red
        $script:HadError = $true
    }
}

# ----------------------------------------------------------------------
#  生成するファイルの内容
# ----------------------------------------------------------------------

$settingsJson = @'
{
    "code-runner.executorMap": {
        "c": "Clear-Host; & \"$workspaceRoot\\build.bat\" \"$dir\" \"$fileName\"",
        "cpp": "Clear-Host; & \"$workspaceRoot\\build.bat\" \"$dir\" \"$fileName\"",
        "s": "Clear-Host; & \"$workspaceRoot\\build.bat\" \"$dir\" \"$fileName\"",
        "java": "Clear-Host; & \"$workspaceRoot\\build.bat\" \"$dir\" \"$fileName\""
    },
    "code-runner.runInTerminal": true,
    "code-runner.saveAllFilesBeforeRun": true,

    "clang-format.executable": "__CLANG_FORMAT_EXE__",
    "clang-format.style": "file",
    "clang-format.fallbackStyle": "LLVM",
    "[c]": {
        "editor.defaultFormatter": "xaver.clang-format",
        "editor.insertSpaces": false,
        "editor.tabSize": 4,
        "editor.detectIndentation": false
    },
    "[cpp]": {
        "editor.defaultFormatter": "xaver.clang-format",
        "editor.insertSpaces": false,
        "editor.tabSize": 4,
        "editor.detectIndentation": false
    }
}
'@

$extensionsJson = @'
{
    "recommendations": [
        "formulahendry.code-runner",
        "ms-vscode.cpptools",
        "xaver.clang-format"
    ]
}
'@

$clangFormat = @'
# .clang-format : setup_v7.bat により自動生成されたファイルです (再実行すると上書きされます)
# 使い方: VS Code で Shift+Alt+F (または右クリック > ドキュメントのフォーマット)
# 変更したい設定は値を書き換えてください。コメントアウトされた行は # を外すと有効になります。
# 公式リファレンス: https://clang.llvm.org/docs/ClangFormatStyleOptions.html
#
# 土台は LLVM スタイルです (下に書いた設定が LLVM の既定を上書きします)。

Language: Cpp
BasedOnStyle: LLVM

# ---------------- インデント ----------------
IndentWidth: 4
TabWidth: 4                             # タブ 1 個の表示幅
UseTab: ForIndentation                  # インデントはタブ、位置そろえ(行末コメントなど)は空白。Never(空白のみ) / Always(すべてタブ)も選べる
ContinuationIndentWidth: 4              # 長い式を折り返したときの字下げ幅
AccessModifierOffset: -4                # public: などの位置
IndentCaseLabels: true                  # switch の case をインデントする
NamespaceIndentation: None              # None / Inner / All
IndentPPDirectives: None                # None / AfterHash / BeforeHash

# ---------------- 波括弧 ----------------
BreakBeforeBraces: Attach               # if (x) { の形 (Allman にすると { を次の行に置く)
# BreakBeforeBraces: Allman             # Allman にする場合は、上の行を消してこちらを有効にする

# ---------------- 1 行にまとめない ----------------
AllowShortIfStatementsOnASingleLine: Never
AllowShortLoopsOnASingleLine: false
AllowShortFunctionsOnASingleLine: None
AllowShortBlocksOnASingleLine: Never
AllowShortCaseLabelsOnASingleLine: false

# ---------------- 行の長さ・折り返し ----------------
ColumnLimit: 100                        # 0 にすると自動折り返しなし
AlignAfterOpenBracket: Align            # 折り返した引数を ( の位置にそろえる
BinPackArguments: true                  # false にすると引数を 1 行に 1 つずつ並べる
BinPackParameters: true
ReflowComments: false                   # コメントを自動で折り返さない (日本語コメントが崩れないように)

# ---------------- 空行 ----------------
MaxEmptyLinesToKeep: 1                  # 連続する空行は 1 行に詰める
SeparateDefinitionBlocks: Always        # 関数・構造体などの定義の間に空行を入れる (Leave にすると触らない)
InsertNewlineAtEOF: true                # ファイル末尾に改行を入れる
KeepEmptyLines:                         # clang-format 19 以降の書き方
  AtStartOfBlock: false                 # { の直後の空行を消す
  AtEndOfFile: false
  AtStartOfFile: false

# ---------------- ポインタ・空白 ----------------
DerivePointerAlignment: false           # ファイルから推測せず、下の設定を使う
PointerAlignment: Right                 # Right: int *p / Left: int* p / Middle: int * p
SpaceBeforeParens: ControlStatements    # for (, if (, while ( だけ空白を入れる (printf( は空白なし)
SpaceAfterCStyleCast: false             # (int) x にするなら true
SpacesBeforeTrailingComments: 2         # 行末コメントの前の空白数
AlignTrailingComments: true             # 行末コメントを縦にそろえる
# AlignConsecutiveAssignments: Consecutive   # 連続する = をそろえる
# AlignConsecutiveDeclarations: Consecutive  # 連続する変数宣言をそろえる

# ---------------- #include ----------------
SortIncludes: Never                     # include を並べ替えない
IncludeBlocks: Preserve                 # include の空行区切りをそのまま残す
'@

$buildBat = @'
@echo off
setlocal EnableExtensions
chcp 65001 >nul

if "%~1"=="" goto :err_noarg1
if "%~2"=="" goto :err_noarg2
if not exist "%~1\" goto :err_nodir
if not exist "%~1\%~2" goto :err_nofile

set "BUILD_DIR=%~1"
set "FILE=%~2"
set "EXT=%~x2"
set "BASE=%~n2"

if /i "%EXT%"==".cpp" ( set "CC=g++" ) else if /i "%EXT%"==".java" ( set "CC=javac" ) else ( set "CC=gcc" )
where %CC% >nul 2>nul
if errorlevel 1 goto :err_nocompiler
if /i "%EXT%"==".java" (
    where java >nul 2>nul
    if errorlevel 1 goto :err_nojava
)

pushd "%BUILD_DIR%"
if errorlevel 1 goto :err_pushd

echo コンパイル中... 対象: %FILE%
if /i "%EXT%"==".cpp" goto :do_cpp
if /i "%EXT%"==".java" goto :do_java
gcc "%FILE%" -o "%BASE%.exe"
goto :compiled
:do_cpp
g++ "%FILE%" -o "%BASE%.exe"
goto :compiled
:do_java
javac -encoding UTF-8 "%FILE%"
:compiled
if errorlevel 1 goto :err_compile

cls
echo ========================================
echo   [実行中] %FILE%
echo ========================================
if /i "%EXT%"==".java" goto :run_java
"%BASE%.exe"
set "RUN_EXIT=%errorlevel%"
goto :finished
:run_java
java -cp . "%BASE%"
set "RUN_EXIT=%errorlevel%"
:finished
echo.
echo ========================================
echo   [終了] 終了コード: %RUN_EXIT%
echo ========================================
popd
exit /b %RUN_EXIT%

:err_noarg1
echo [エラー] ソースファイルのディレクトリが指定されていません。
echo 使用方法: build.bat [ディレクトリ] [ファイル名]
exit /b 1
:err_noarg2
echo [エラー] ソースファイル名が指定されていません。
echo 使用方法: build.bat [ディレクトリ] [ファイル名]
exit /b 1
:err_nodir
echo [エラー] ディレクトリが見つかりません: "%~1"
exit /b 1
:err_nofile
echo [エラー] ファイルが見つかりません: "%~1\%~2"
exit /b 1
:err_nocompiler
echo [エラー] コンパイラ %CC% が見つかりません。インストールして PATH を通してください。
exit /b 1
:err_nojava
echo [エラー] java コマンドが見つかりません。JDK をインストールして PATH を通してください。
exit /b 1
:err_pushd
echo [エラー] ディレクトリへ移動できません: "%BUILD_DIR%"
exit /b 1
:err_compile
echo.
echo [コンパイルエラー] プログラムは実行しません。
popd
exit /b 1
'@

$envScript = @'
# project-env : setup_v7.bat により自動生成されたファイルです (手動で編集しても再セットアップで更新されます)
# どのサブフォルダからでも使えるよう、すべて global スコープで定義します。

$global:ProjectEnvRoot = Split-Path -Parent $PSScriptRoot
$global:ProjectEnvServer = 'ex.kut.jp'
$global:ProjectEnvAlias = 'info-server'   # submit 用: ~/.ssh/config のホストエイリアス

function global:Write-ProjectEnvError {
    param([string]$Message)
    Write-Host "[エラー] $Message" -ForegroundColor Red
}

# ----------------------------------------------------------------------
#  汎用・ファイル操作・ビルドコマンド
# ----------------------------------------------------------------------

function global:touch {
    $names = @(foreach ($a in $args) { $a })
    if ($names.Count -eq 0) {
        Write-Host '使用方法:'
        Write-Host '  touch [ファイル名] [ファイル名 ...]'
        return
    }
    foreach ($name in $names) {
        try {
            $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath([string]$name)
            if (Test-Path -LiteralPath $full -PathType Container) {
                Write-ProjectEnvError "ディレクトリは指定できません: $name"
                continue
            }
            if (Test-Path -LiteralPath $full -PathType Leaf) {
                (Get-Item -LiteralPath $full).LastWriteTime = Get-Date
                Write-Host "[更新] $name"
            } else {
                $parent = [System.IO.Path]::GetDirectoryName($full)
                if ($parent -and -not (Test-Path -LiteralPath $parent)) {
                    [void][System.IO.Directory]::CreateDirectory($parent)
                }
                [System.IO.File]::Create($full).Dispose()
                Write-Host "[作成] $name"
            }
        } catch {
            Write-ProjectEnvError "$name を処理できませんでした: $($_.Exception.Message)"
        }
    }
}

function global:build {
    $names = @(foreach ($a in $args) { $a })
    if ($names.Count -ne 1) {
        Write-Host '使用方法:'
        Write-Host '  build [ファイル名]'
        Write-Host ''
        Write-Host '例:'
        Write-Host '  build main.c'
        Write-Host '  build Main.java'
        return
    }
    $target = [string]$names[0]
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($target)
    if (Test-Path -LiteralPath $full -PathType Container) {
        Write-ProjectEnvError "ディレクトリではなくファイルを指定してください: $target"
        return
    }
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        Write-ProjectEnvError "ファイルが見つかりません: $target"
        return
    }
    $buildBat = Join-Path $global:ProjectEnvRoot 'build.bat'
    if (-not (Test-Path -LiteralPath $buildBat -PathType Leaf)) {
        Write-ProjectEnvError "build.bat が見つかりません: $buildBat (setup_v7.bat を再実行してください)"
        return
    }
    $item = Get-Item -LiteralPath $full
    $dir = $item.DirectoryName
    if ($dir.EndsWith('\')) { $dir = $dir + '.' }
    & $buildBat $dir $item.Name
}

function global:delbuild {
    $root = $global:ProjectEnvRoot
    $skipDirs = @('.git', '.vscode', 'tools')
    $targets = New-Object System.Collections.ArrayList
    $all = Get-ChildItem -LiteralPath $root -Recurse -File -Force -ErrorAction SilentlyContinue
    foreach ($f in $all) {
        if (($f.Extension -ine '.exe') -and ($f.Extension -ine '.class')) { continue }
        $rel = $f.FullName.Substring($root.Length).TrimStart('\')
        $parts = $rel.Split('\')
        $skip = $false
        for ($i = 0; $i -lt $parts.Length - 1; $i++) {
            if ($skipDirs -contains $parts[$i]) { $skip = $true }
        }
        if (-not $skip) { [void]$targets.Add($f) }
    }
    if ($targets.Count -eq 0) {
        Write-Host '削除対象の .exe / .class ファイルはありません。'
        return
    }
    $deleted = 0
    foreach ($f in $targets) {
        $rel = $f.FullName.Substring($root.Length).TrimStart('\')
        try {
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
            Write-Host "[削除] $rel"
            $deleted++
        } catch {
            Write-ProjectEnvError "削除できませんでした: $rel ($($_.Exception.Message))"
        }
    }
    Write-Host "$deleted 個のファイルを削除しました。"
}

# ----------------------------------------------------------------------
#  外部プロセス・SSH/SCP 共通ヘルパー
# ----------------------------------------------------------------------

# Windows の CommandLineToArgvW 規則に沿って 1 つの引数をクォートする (PowerShell 5.1 / 7 共通)
function global:ConvertTo-ProjectEnvArgument {
    param([string]$Value)
    if ($Value -eq '') { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $bs = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq [char]'\') {
            $bs++
        } elseif ($ch -eq [char]'"') {
            [void]$sb.Append(('\' * ($bs * 2 + 1)))
            [void]$sb.Append('"')
            $bs = 0
        } else {
            if ($bs -gt 0) { [void]$sb.Append(('\' * $bs)); $bs = 0 }
            [void]$sb.Append($ch)
        }
    }
    if ($bs -gt 0) { [void]$sb.Append(('\' * ($bs * 2))) }
    [void]$sb.Append('"')
    return $sb.ToString()
}

function global:Invoke-ProjectEnvProcess {
    param(
        [string]$FilePath,
        [string[]]$ArgumentList,
        [string]$WorkingDirectory,
        [hashtable]$Environment,
        [bool]$Capture = $false
    )
    $quoted = @()
    foreach ($a in $ArgumentList) { $quoted += (ConvertTo-ProjectEnvArgument $a) }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = ($quoted -join ' ')
    $psi.UseShellExecute = $false
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
    if ($Environment) {
        foreach ($k in $Environment.Keys) { $psi.EnvironmentVariables[[string]$k] = [string]$Environment[$k] }
    }
    if ($Capture) {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = $utf8
        $psi.StandardErrorEncoding = $utf8
    }
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = ''
    $err = ''
    if ($Capture) {
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        $p.WaitForExit()
        $out = $outTask.Result
        $err = $errTask.Result
    } else {
        $p.WaitForExit()
    }
    return [pscustomobject]@{ ExitCode = [int]$p.ExitCode; StdOut = $out; StdErr = $err }
}

# リモートのディレクトリ指定を検証して正規化する (末尾に / を付ける)。
# 空白や制御文字・シェル特殊文字・先頭 '-' は受け付けない。
function global:Test-ProjectEnvRemotePath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw '送信先ディレクトリが指定されていません。'
    }
    $p = $Path.Trim()
    if ($p.Length -gt 1024) { throw '送信先ディレクトリが長すぎます。' }
    if ($p.StartsWith('-')) {
        throw "送信先ディレクトリを '-' から始めることはできません: $p"
    }
    if ($p -notmatch '^[\p{L}\p{N}_.+/~-]+$') {
        throw "送信先ディレクトリに使用できない文字が含まれています: $p (英数字, _ . + - / ~ のみ使用できます。空白や制御文字も使えません)"
    }
    if ($p.IndexOf('~') -ge 0) {
        if (-not ($p -eq '~' -or $p.StartsWith('~/')) -or $p.IndexOf('~', 1) -ge 0) {
            throw "~ は先頭 (~/work/ のような形) でのみ使用できます: $p"
        }
    }
    if (-not $p.EndsWith('/')) { $p = $p + '/' }
    return $p
}

# sshpass の有無に応じて ssh / scp を実行する共通処理
function global:Invoke-ProjectEnvTool {
    param(
        [string]$Tool,
        [string[]]$ToolArgs,
        [string]$Wd,
        [string]$Ssh,
        [string]$Scp,
        [string]$Sshpass,
        [hashtable]$EnvVars,
        [bool]$Capture
    )
    if ($Sshpass) {
        $list = @('-e', $Tool) + $ToolArgs
        return (Invoke-ProjectEnvProcess -FilePath $Sshpass -ArgumentList $list -WorkingDirectory $Wd -Environment $EnvVars -Capture $Capture)
    }
    $exe = $Ssh
    if ($Tool -eq 'scp') { $exe = $Scp }
    return (Invoke-ProjectEnvProcess -FilePath $exe -ArgumentList $ToolArgs -WorkingDirectory $Wd -Environment $EnvVars -Capture $Capture)
}

# パスワード自動入力用環境変数 (sshpass または SSH_ASKPASS) を準備する
function global:New-ProjectEnvPasswordAuth {
    param(
        [string]$Password,
        [string]$ConfigLabel
    )
    $sshpassPath = ''
    $envVars = @{}
    $askpass = $null
    $useAuto = $false

    if ([string]::IsNullOrEmpty($Password)) {
        return [pscustomobject]@{ Sshpass = ''; EnvVars = $envVars; AskpassFile = $null; UseAuto = $false }
    }

    Write-Host "[注意] $ConfigLabel にパスワードが平文で保存されています。可能なら SSH 公開鍵認証を使ってください。" -ForegroundColor Yellow
    $sshpass = Get-Command sshpass -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($sshpass) {
        $envVars['SSHPASS'] = $Password
        $sshpassPath = $sshpass.Source
        $useAuto = $true
    } else {
        $askpass = Join-Path ([System.IO.Path]::GetTempPath()) ('projenv_askpass_' + [guid]::NewGuid().ToString('N') + '.bat')
        # cmd の set /p は先頭 '=' で構文エラーになり先頭空白も削るため、PowerShell 経由で環境変数をそのまま出力する
        $askBat = '@echo off' + "`r`n" + 'powershell.exe -NoLogo -NoProfile -Command "try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}; [Console]::Out.Write($env:PROJENV_PW)"' + "`r`n"
        [System.IO.File]::WriteAllText($askpass, $askBat, (New-Object System.Text.ASCIIEncoding))
        $envVars['SSH_ASKPASS'] = $askpass
        $envVars['SSH_ASKPASS_REQUIRE'] = 'force'
        $envVars['PROJENV_PW'] = $Password
        $useAuto = $true
    }

    return [pscustomobject]@{ Sshpass = $sshpassPath; EnvVars = $envVars; AskpassFile = $askpass; UseAuto = $useAuto }
}

# ----------------------------------------------------------------------
#  共通コマンド: up / upall (up_config.txt 利用)
# ----------------------------------------------------------------------

function global:Get-ProjectEnvUpConfig {
    $config = Join-Path $global:ProjectEnvRoot 'up_config.txt'
    if (-not (Test-Path -LiteralPath $config -PathType Leaf)) {
        throw "接続設定ファイルが見つかりません: $config (setup_v7.bat を再実行するか、up_config.txt を作成してください)"
    }
    $map = @{}
    $lineNo = 0
    foreach ($raw in [System.IO.File]::ReadAllLines($config, [System.Text.Encoding]::UTF8)) {
        $lineNo++
        $line = $raw.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -le 0) {
            throw "up_config.txt の $lineNo 行目の形式が不正です (KEY=VALUE の形式で記述してください)。"
        }
        $key = $line.Substring(0, $eq).Trim().ToUpperInvariant()
        $val = $line.Substring($eq + 1).Trim()
        $map[$key] = $val
    }

    $hostName = ''
    if ($map.ContainsKey('HOST') -and -not [string]::IsNullOrWhiteSpace($map['HOST'])) {
        $hostName = $map['HOST']
    } elseif ($map.ContainsKey('SERVER') -and -not [string]::IsNullOrWhiteSpace($map['SERVER'])) {
        $hostName = $map['SERVER']
    }
    if ([string]::IsNullOrWhiteSpace($hostName)) {
        throw "up_config.txt の HOST (または SERVER) が設定されていません。$config を編集してください。"
    }
    if ($hostName.StartsWith('-') -or $hostName -notmatch '^[A-Za-z0-9\[][A-Za-z0-9._:\-\[\]]*$') {
        throw "up_config.txt の HOST に使用できない文字が含まれています: $hostName"
    }

    $user = ''
    if ($map.ContainsKey('USER')) { $user = $map['USER'] }
    if ([string]::IsNullOrWhiteSpace($user)) {
        throw "up_config.txt の USER が設定されていません。$config を編集してください。"
    }
    if ($user.StartsWith('-') -or $user -notmatch '^[A-Za-z0-9._][A-Za-z0-9._-]*$') {
        throw "up_config.txt の USER に使用できない文字が含まれています。"
    }

    $port = 22
    if ($map.ContainsKey('PORT') -and -not [string]::IsNullOrWhiteSpace($map['PORT'])) {
        $pv = 0
        if (-not [int]::TryParse($map['PORT'], [ref]$pv) -or $pv -lt 1 -or $pv -gt 65535) {
            throw "up_config.txt の PORT は 1～65535 の整数で指定してください: $($map['PORT'])"
        }
        $port = $pv
    }

    $identity = ''
    if ($map.ContainsKey('IDENTITY_FILE') -and -not [string]::IsNullOrWhiteSpace($map['IDENTITY_FILE'])) {
        $idRaw = $map['IDENTITY_FILE']
        if (($idRaw.StartsWith('"') -and $idRaw.EndsWith('"')) -or ($idRaw.StartsWith("'") -and $idRaw.EndsWith("'"))) {
            if ($idRaw.Length -ge 2) { $idRaw = $idRaw.Substring(1, $idRaw.Length - 2).Trim() }
        }
        if ($idRaw -eq '~') {
            $idRaw = $env:USERPROFILE
        } elseif ($idRaw.StartsWith('~/') -or $idRaw.StartsWith('~\')) {
            $idRaw = Join-Path $env:USERPROFILE ($idRaw.Substring(2))
        }
        if (-not (Test-Path -LiteralPath $idRaw -PathType Leaf)) {
            throw "up_config.txt の IDENTITY_FILE が見つかりません: $idRaw"
        }
        $identity = $idRaw
    }

    $password = ''
    if ($map.ContainsKey('PASSWORD')) { $password = $map['PASSWORD'] }

    return [pscustomobject]@{
        Host         = $hostName
        User         = $user
        Port         = $port
        IdentityFile = $identity
        Password     = $password
    }
}

function global:Invoke-ProjectEnvUpTransfer {
    param(
        [string[]]$Files,
        [string]$RemoteDirectory
    )
    $scp = Get-Command scp.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $scp) { throw 'scp コマンドが見つかりません。Windows の「OpenSSH クライアント」を有効にしてください。' }
    if (-not $Files -or $Files.Count -eq 0) { throw '転送対象のファイルがありません。' }

    $remoteDir = Test-ProjectEnvRemotePath -Path $RemoteDirectory
    $cfg = Get-ProjectEnvUpConfig
    $wd = [System.IO.Path]::GetDirectoryName($Files[0])
    foreach ($f in $Files) {
        if ([System.IO.Path]::GetDirectoryName($f) -ne $wd) {
            throw '転送するファイルは同じフォルダのものだけ指定できます。'
        }
    }

    $target = "$($cfg.User)@$($cfg.Host)"
    $baseOpts = @('-P', [string]$cfg.Port, '-o', 'ConnectTimeout=15')
    if ($cfg.IdentityFile) {
        $baseOpts += @('-i', $cfg.IdentityFile)
    }

    $auth = $null
    try {
        $auth = New-ProjectEnvPasswordAuth -Password $cfg.Password -ConfigLabel 'up_config.txt'
        if ($auth.UseAuto) {
            $baseOpts += @('-o', 'NumberOfPasswordPrompts=1')
        }

        $batches = New-Object System.Collections.ArrayList
        $cur = New-Object System.Collections.ArrayList
        $curLen = 0
        foreach ($f in $Files) {
            $rel = './' + [System.IO.Path]::GetFileName($f)
            if ($cur.Count -gt 0 -and ($curLen + $rel.Length + 4) -gt 24000) {
                [void]$batches.Add(@($cur.ToArray()))
                $cur = New-Object System.Collections.ArrayList
                $curLen = 0
            }
            [void]$cur.Add($rel)
            $curLen += $rel.Length + 4
        }
        if ($cur.Count -gt 0) { [void]$batches.Add(@($cur.ToArray())) }

        Write-Host "転送先: $($cfg.Host):$remoteDir (ポート: $($cfg.Port) / 対象: $($Files.Count) 件)"
        $sent = 0
        for ($bi = 0; $bi -lt $batches.Count; $bi++) {
            $batch = $batches[$bi]
            $toolArgs = @()
            foreach ($o in $baseOpts) { $toolArgs += $o }
            foreach ($item in $batch) { $toolArgs += $item }
            $toolArgs += ($target + ':' + $remoteDir)

            $r = Invoke-ProjectEnvTool -Tool 'scp' -ToolArgs $toolArgs -Wd $wd -Ssh '' -Scp $scp.Source -Sshpass $auth.Sshpass -EnvVars $auth.EnvVars -Capture $false
            if ($r.ExitCode -ne 0) {
                throw "ファイル転送に失敗しました (終了コード: $($r.ExitCode))"
            }
            $sent += $batch.Count
        }
        Write-Host "[成功] $sent 個のファイルを $($cfg.Host):$remoteDir へ転送しました (終了コード: 0)" -ForegroundColor Green
    } finally {
        if ($auth -and $auth.AskpassFile) {
            Remove-Item -LiteralPath $auth.AskpassFile -Force -ErrorAction SilentlyContinue
        }
    }
}

function global:up {
    $names = @(foreach ($a in $args) { $a })
    $usage = {
        Write-Host '使用方法:'
        Write-Host '  up [カレントディレクトリのファイル] [up先フォルダ]'
        Write-Host ''
        Write-Host '例:'
        Write-Host '  up sample.txt /home/user/dest/'
        Write-Host '  up main.c ~/work/'
    }
    if ($names.Count -eq 0) { & $usage; return }
    if ($names.Count -eq 1) {
        Write-ProjectEnvError '引数が不足しています。up先フォルダを指定してください。'
        & $usage
        return
    }
    if ($names.Count -gt 2) {
        Write-ProjectEnvError '引数が多すぎます。'
        & $usage
        return
    }

    $src = [string]$names[0]
    $dest = [string]$names[1]
    if ([string]::IsNullOrWhiteSpace($src)) {
        Write-ProjectEnvError '送信するファイル名が指定されていません。'
        & $usage
        return
    }
    if ([string]::IsNullOrWhiteSpace($dest)) {
        Write-ProjectEnvError 'up先フォルダが指定されていません。'
        & $usage
        return
    }

    try {
        $cwd = (Get-Location).ProviderPath
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($src)
        $parentDir = [System.IO.Path]::GetDirectoryName($full)
        # ドライブルート指定時など GetDirectoryName が $null を返す場合の例外を防ぐ
        if ([string]::IsNullOrEmpty($parentDir) -or ($parentDir.TrimEnd('\') -ine $cwd.TrimEnd('\'))) {
            Write-ProjectEnvError "カレントディレクトリ内のファイルのみ指定できます: $src"
            return
        }
        if (Test-Path -LiteralPath $full -PathType Container) {
            Write-ProjectEnvError "ディレクトリではなくファイルを指定してください: $src"
            return
        }
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
            Write-ProjectEnvError "ファイルが見つかりません: $src"
            return
        }
        Invoke-ProjectEnvUpTransfer -Files @($full) -RemoteDirectory $dest
    } catch {
        Write-ProjectEnvError $_.Exception.Message
    }
}

function global:upall {
    $names = @(foreach ($a in $args) { $a })
    $usage = {
        Write-Host '使用方法:'
        Write-Host '  upall [up先フォルダ]'
        Write-Host ''
        Write-Host '例:'
        Write-Host '  upall /home/user/dest/'
        Write-Host '  upall ~/work/'
    }
    if ($names.Count -eq 0) { & $usage; return }
    if ($names.Count -gt 1) {
        Write-ProjectEnvError '引数が多すぎます。'
        & $usage
        return
    }

    $dest = [string]$names[0]
    if ([string]::IsNullOrWhiteSpace($dest)) {
        Write-ProjectEnvError 'up先フォルダが指定されていません。'
        & $usage
        return
    }

    try {
        $null = Test-ProjectEnvRemotePath -Path $dest
        $cwd = (Get-Location).ProviderPath
        $allFiles = @(Get-ChildItem -LiteralPath $cwd -File)
        $files = @()
        $excluded = 0
        foreach ($f in $allFiles) {
            if ($f.Extension -ieq '.exe') {
                $excluded++
            } else {
                $files += $f.FullName
            }
        }
        if ($files.Count -eq 0) {
            Write-Host '[情報] カレントディレクトリに転送対象のファイルがありません (.exe のみ、またはファイルなし)。' -ForegroundColor Yellow
            return
        }
        if ($excluded -gt 0) {
            Write-Host "[情報] .exe ファイル $excluded 個を除外し、$($files.Count) 個のファイルを転送します。"
        }
        Invoke-ProjectEnvUpTransfer -Files $files -RemoteDirectory $dest
    } catch {
        Write-ProjectEnvError $_.Exception.Message
    }
}

# ----------------------------------------------------------------------
#  AIS 専用接続・提出処理 (submit 用: info-server -> tools\kutup.config)
# ----------------------------------------------------------------------

function global:Get-ProjectEnvCredentials {
    $config = Join-Path $global:ProjectEnvRoot 'tools\kutup.config'
    if (-not (Test-Path -LiteralPath $config -PathType Leaf)) {
        throw "認証設定ファイルが見つかりません: $config (setup_v7.bat を再実行してください)"
    }
    $user = ''
    $pass = ''
    foreach ($line in [System.IO.File]::ReadAllLines($config)) {
        if ($line -match '^\s*USER\s*=(.*)$') {
            $user = $matches[1].Trim()
        } elseif ($line -match '^\s*PASSWORD\s*=(.*)$') {
            $pass = $matches[1].TrimEnd("`r", "`n")
        }
    }
    if ([string]::IsNullOrWhiteSpace($user)) {
        throw 'tools\kutup.config の USER が設定されていません。USER= の後ろにユーザー名を書いてください。'
    }
    if ($user -notmatch '^[A-Za-z0-9._][A-Za-z0-9._-]*$') {
        throw 'tools\kutup.config の USER に使用できない文字が含まれています。'
    }
    return [pscustomobject]@{ User = $user; Password = $pass }
}

function global:Test-ProjectEnvConnection {
    $server = $global:ProjectEnvServer
    try {
        [void][System.Net.Dns]::GetHostAddresses($server)
    } catch {
        throw "$server の名前解決 (DNS) に失敗しました。ネットワークと学内LAN/VPNへの接続を確認してください。"
    }
    $client = New-Object System.Net.Sockets.TcpClient
    $timedOut = $false
    $detail = ''
    try {
        $async = $client.BeginConnect($server, 22, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne(3000, $false)) {
            $timedOut = $true
        } else {
            $client.EndConnect($async)
        }
    } catch {
        $detail = $_.Exception.Message
    } finally {
        $client.Close()
    }
    if ($timedOut) {
        throw "$server の TCP 22 番ポートへ接続できません (3秒でタイムアウト)。学内LANまたはVPNへの接続を確認してください。"
    }
    if ($detail) {
        throw "$server の TCP 22 番ポートへ接続できません: $detail 学内LANまたはVPNへの接続を確認してください。"
    }
}

function global:Write-ProjectEnvServerResponse {
    param([string]$StdOut, [string]$StdErr)
    Write-Host '--- サーバーからの応答 ---'
    $any = $false
    if (-not [string]::IsNullOrEmpty($StdOut)) {
        Write-Host ($StdOut.TrimEnd("`r", "`n"))
        $any = $true
    }
    if (-not [string]::IsNullOrEmpty($StdErr)) {
        Write-Host ($StdErr.TrimEnd("`r", "`n"))
        $any = $true
    }
    if (-not $any) { Write-Host '(サーバーからの出力はありません)' }
    Write-Host '--------------------------'
}

function global:Invoke-ProjectEnvOperation {
    param(
        [hashtable]$Op,
        [string]$Target,
        [string[]]$Options,
        [string]$Ssh,
        [string]$Scp,
        [string]$Sshpass,
        [hashtable]$EnvVars,
        [bool]$Capture
    )
    $toolArgs = @()
    foreach ($o in $Options) { $toolArgs += $o }

    if ($Op.Kind -eq 'scp') {
        $files = @($Op.Files)
        $remoteDir = [string]$Op.RemoteDirectory
        $wd = [System.IO.Path]::GetDirectoryName($files[0])
        foreach ($f in $files) {
            if ([System.IO.Path]::GetDirectoryName($f) -ne $wd) { throw '転送するファイルは同じフォルダのものだけ指定できます。' }
            $toolArgs += ('./' + [System.IO.Path]::GetFileName($f))
        }
        $toolArgs += ($Target + ':' + $remoteDir)
        Write-Host "転送中: $Target (送信先: $remoteDir)"
        $r = Invoke-ProjectEnvTool -Tool 'scp' -ToolArgs $toolArgs -Wd $wd -Ssh $Ssh -Scp $Scp -Sshpass $Sshpass -EnvVars $EnvVars -Capture $false
        if ($r.ExitCode -eq 0) {
            Write-Host "[成功] $($files.Count) 個のファイルを ${Target}:$remoteDir へ転送しました。" -ForegroundColor Green
        }
        return [int]$r.ExitCode
    }

    $remoteCmd = [string]$Op.RemoteCommand
    $toolArgs += $Target
    $toolArgs += $remoteCmd
    Write-Host "サーバー上でコマンドを実行します ($Target): $remoteCmd"
    if ($Capture) {
        $r = Invoke-ProjectEnvTool -Tool 'ssh' -ToolArgs $toolArgs -Wd '' -Ssh $Ssh -Scp $Scp -Sshpass $Sshpass -EnvVars $EnvVars -Capture $true
        Write-ProjectEnvServerResponse -StdOut $r.StdOut -StdErr $r.StdErr
    } else {
        Write-Host '--- サーバーからの応答 ---'
        $r = Invoke-ProjectEnvTool -Tool 'ssh' -ToolArgs $toolArgs -Wd '' -Ssh $Ssh -Scp $Scp -Sshpass $Sshpass -EnvVars $EnvVars -Capture $false
        Write-Host '--------------------------'
    }
    if ($r.ExitCode -eq 0) {
        Write-Host '[完了] サーバー上のコマンドが正常に終了しました (終了コード: 0)' -ForegroundColor Green
    }
    return [int]$r.ExitCode
}

function global:Invoke-ProjectEnvOperations {
    param([object[]]$Operations)

    $ssh = Get-Command ssh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $scp = Get-Command scp.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $ssh) { throw 'ssh コマンドが見つかりません。Windows の「OpenSSH クライアント」を有効にしてください。' }
    if (-not $scp) { throw 'scp コマンドが見つかりません。Windows の「OpenSSH クライアント」を有効にしてください。' }

    foreach ($op in $Operations) {
        if ($op.Kind -eq 'scp') {
            $op.RemoteDirectory = Test-ProjectEnvRemotePath -Path $op.RemoteDirectory
        }
    }

    # ---- 1) 優先接続: info-server ----
    $aliasName = $global:ProjectEnvAlias
    $aliasOpts = @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15')
    $failIndex = -1
    $failCode = 0
    for ($i = 0; $i -lt $Operations.Count; $i++) {
        $code = Invoke-ProjectEnvOperation -Op $Operations[$i] -Target $aliasName -Options $aliasOpts -Ssh $ssh.Source -Scp $scp.Source -Sshpass '' -EnvVars @{} -Capture $true
        if ($code -ne 0) {
            $failIndex = $i
            $failCode = $code
            break
        }
    }
    if ($failIndex -lt 0) { return }
    if ($failIndex -gt 0) {
        if ($Operations[$failIndex].Kind -eq 'scp') {
            throw "SCP 転送に失敗しました (終了コード: $failCode)"
        }
        throw "サーバー上のコマンドがエラーで終了しました (終了コード: $failCode)"
    }

    # ---- 2) フォールバック: kutup.config の USER@ex.kut.jp ----
    $auth = $null
    try {
        Write-Host "[情報] $aliasName での接続に失敗したため、kutup.config の設定で $($global:ProjectEnvServer) へ接続します..." -ForegroundColor Yellow

        $cred = Get-ProjectEnvCredentials
        Test-ProjectEnvConnection

        $server = $global:ProjectEnvServer
        $target = "$($cred.User)@$server"
        $auth = New-ProjectEnvPasswordAuth -Password $cred.Password -ConfigLabel 'tools\kutup.config'
        $opts = @('-o', 'NumberOfPasswordPrompts=1')

        foreach ($op in $Operations) {
            $code = Invoke-ProjectEnvOperation -Op $op -Target $target -Options $opts -Ssh $ssh.Source -Scp $scp.Source -Sshpass $auth.Sshpass -EnvVars $auth.EnvVars -Capture $auth.UseAuto
            if ($code -ne 0) {
                if ($op.Kind -eq 'scp') {
                    throw "SCP 転送に失敗しました (終了コード: $code)"
                }
                throw "サーバー上のコマンドがエラーで終了しました (終了コード: $code)"
            }
        }
    } finally {
        if ($auth -and $auth.AskpassFile) {
            Remove-Item -LiteralPath $auth.AskpassFile -Force -ErrorAction SilentlyContinue
        }
    }
}

function global:Get-ProjectEnvAisClass {
    param([string]$Directory)
    $config = Join-Path $Directory 'ais.config'
    if (-not (Test-Path -LiteralPath $config -PathType Leaf)) {
        Write-ProjectEnvError 'ais.config が見つかりません。課題フォルダ (例: 01) へ移動して実行してください。(aisnew で作成できます)'
        return $null
    }
    foreach ($line in [System.IO.File]::ReadAllLines($config)) {
        if ($line -match '^\s*CLASS\s*=\s*([0-9]{1,2})\s*$') {
            return $matches[1].PadLeft(2, '0')
        }
    }
    Write-ProjectEnvError 'ais.config の CLASS の設定が不正です。(例: CLASS=01)'
    return $null
}

# ----------------------------------------------------------------------
#  test
# ----------------------------------------------------------------------

function global:Get-ProjectEnvTestTemplateText {
    return (@(
        '# ============================================================',
        '#  test コマンド用テストファイル (.test) の書き方',
        '# ============================================================',
        '# 1. ファイル名:',
        '#    テストしたいソースファイルと同じ名前にしてください。',
        '#    (例: main.c -> main.test / a.cpp -> a.test)',
        '#',
        '# 2. 書き方ルール:',
        '#    ・「=== input ===」のみの行の下に、標準入力の内容を書きます。',
        '#    ・「=== output ===」のみの行の下に、期待する出力を書きます。',
        '#    ・この2つの区切りを繰り返すと、複数のテストケースを書けます。',
        '#    ・最初の「=== input ===」より上の行 (この説明など) は無視されます。',
        '#',
        '# 3. 記入例 (2つの数を足すプログラムの場合):',
        '#    === input ===',
        '#    2 3',
        '#    === output ===',
        '#    5',
        '#',
        '#    === input ===',
        '#    -10 4',
        '#    === output ===',
        '#    -6',
        '#',
        '# 4. 実行方法:',
        '#    test ファイル名   (例: test main.c)',
        '# ============================================================',
        '',
        '=== input ===',
        '',
        '=== output ===',
        ''
    ) -join "`r`n") + "`r`n"
}

function global:New-ProjectEnvTestTemplateFile {
    param(
        [string]$Directory,
        [string]$FileName = 'sample.test'
    )
    $tf = Join-Path $Directory $FileName
    if (Test-Path -LiteralPath $tf -PathType Leaf) {
        return [pscustomobject]@{ Created = $false; Path = $tf }
    }
    [System.IO.File]::WriteAllText($tf, (Get-ProjectEnvTestTemplateText), (New-Object System.Text.UTF8Encoding($false)))
    return [pscustomobject]@{ Created = $true; Path = $tf }
}

function global:Resolve-ProjectEnvFile {
    param([string]$Name)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Name)
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "ファイルが見つかりません: $Name" }
    return $full
}

function global:Invoke-ProjectEnvCapture {
    param([string]$File, [string[]]$Arguments, [string]$InputText = '', [int]$TimeoutMs = 60000, [string]$Wd)
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = (@($Arguments | ForEach-Object { ConvertTo-ProjectEnvArgument $_ }) -join ' ')
    $psi.WorkingDirectory = $Wd
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)
    $psi.StandardErrorEncoding = New-Object Text.UTF8Encoding($false)
    $p = [Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEndAsync()
    $e = $p.StandardError.ReadToEndAsync()
    $inputTimedOut = $false
    try {
        $b = (New-Object Text.UTF8Encoding($false)).GetBytes($InputText)
        $w = $p.StandardInput.BaseStream.WriteAsync($b, 0, $b.Length)
        if ($w.Wait($TimeoutMs)) {
            $p.StandardInput.Close()
        } else {
            # 書き込み待ちでタイムアウトした場合は Close() で詰まらないよう即打ち切る
            $inputTimedOut = $true
        }
    } catch { }
    $timeout = $inputTimedOut -or (-not $p.WaitForExit($TimeoutMs))
    if ($timeout) { try { $p.Kill() } catch { }; $p.WaitForExit() }
    return [pscustomobject]@{ ExitCode = $p.ExitCode; StdOut = $o.Result; StdErr = $e.Result; TimedOut = $timeout }
}

function global:ConvertTo-ProjectEnvNormal {
    param([string]$Text)
    return (@($Text -split "\r?\n" | ForEach-Object { $_.TrimEnd() }) -join "`n").TrimEnd("`n")
}

function global:test {
    if ($args.Count -ne 1) { Write-Host '使用方法: test [ファイル名]'; return }
    $tmp = $null
    try {
        $src = Resolve-ProjectEnvFile ([string]$args[0])
        $ext = [IO.Path]::GetExtension($src).ToLower()
        if (@('.c', '.cpp', '.java') -notcontains $ext) { throw '対応しているのは .c / .cpp / .java です。' }
        $dir = [IO.Path]::GetDirectoryName($src)
        $base = [IO.Path]::GetFileNameWithoutExtension($src)
        $tf = Join-Path $dir "$base.test"
        if (-not (Test-Path -LiteralPath $tf)) {
            $res = New-ProjectEnvTestTemplateFile -Directory $dir -FileName "$base.test"
            Write-Host "テンプレートを作成しました: $($res.Path)"
            Write-Host 'ファイル内の書き方に沿って入力例と出力例を書いて、もう一度実行してください。'
            return
        }
        $cases = @()
        $mode = ''
        $cur = $null
        foreach ($line in [IO.File]::ReadAllLines($tf)) {
            if ($line -eq '=== input ===') { $cur = @{ In = ''; Out = '' }; $cases += $cur; $mode = 'In' }
            elseif ($line -eq '=== output ===') { $mode = 'Out' }
            elseif ($cur) { $cur[$mode] += $line + "`n" }
        }
        $cases = @($cases | Where-Object { $_.Out.Trim() })
        if (-not $cases.Count) { throw "出力例がありません: $tf" }
        $tmp = Join-Path $env:TEMP ('pe_test_' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($tmp)
        if ($ext -eq '.java') {
            $cc = 'javac'; $ca = @('-encoding', 'UTF-8', '-d', $tmp, [IO.Path]::GetFileName($src))
        } else {
            $cc = 'gcc'; if ($ext -eq '.cpp') { $cc = 'g++' }
            $ca = @([IO.Path]::GetFileName($src), '-o', "$tmp\a.exe")
        }
        $tool = Get-Command "$cc.exe" -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $tool) { throw "$cc が見つかりません。" }
        $r = Invoke-ProjectEnvCapture -File $tool.Source -Arguments $ca -Wd $dir
        if ($r.StdErr) { Write-Host $r.StdErr }
        if ($r.ExitCode -ne 0 -or $r.TimedOut) { throw 'コンパイルに失敗しました。' }
        $passed = 0
        for ($i = 0; $i -lt $cases.Count; $i++) {
            if ($ext -eq '.java') {
                $javaTool = Get-Command java.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if (-not $javaTool) { throw 'java が見つかりません。' }
                $run = $javaTool.Source
                $ra = @('-Dfile.encoding=UTF-8', '-Dstdout.encoding=UTF-8', '-cp', $tmp, $base)
            } else { $run = "$tmp\a.exe"; $ra = @() }
            $r = Invoke-ProjectEnvCapture -File $run -Arguments $ra -InputText $cases[$i].In -TimeoutMs 10000 -Wd $dir
            $want = ConvertTo-ProjectEnvNormal $cases[$i].Out
            $got = ConvertTo-ProjectEnvNormal $r.StdOut
            if (-not $r.TimedOut -and $r.ExitCode -eq 0 -and $want -ceq $got) {
                $passed++
                Write-Host "[$($i + 1)] PASS" -ForegroundColor Green
            } else {
                Write-Host "[$($i + 1)] FAIL" -ForegroundColor Red
                if ($r.TimedOut) { Write-Host '時間切れ (10秒)' } elseif ($r.ExitCode -ne 0) { Write-Host "終了コード: $($r.ExitCode) $($r.StdErr)" }
                Write-Host "--- 期待値 ---`n$want`n--- 実出力 ---`n$got"
            }
        }
        Write-Host "$passed / $($cases.Count) PASS"
    } catch { Write-ProjectEnvError $_.Exception.Message }
    finally { if ($tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } }
}

# ----------------------------------------------------------------------
#  コマンドメタデータ・セットアップ種別レジストリ・段階的ヘルプ
# ----------------------------------------------------------------------

$global:ProjectEnvDeprecatedCommands = @{
    'aicheck' = 'AI 機能は削除されました。'
    'kutup' = '廃止されました。代わりに "up" または "upall" を使用してください (詳細: help up / help upall)。'
    'aisup' = '廃止されました。代わりに "up" または "upall"、提出には "submit" を使用してください。'
}

$global:ProjectEnvCommandRegistry = [ordered]@{
    'help' = @{
        Scope     = 'common'
        Signature = 'help [コマンド名]'
        Summary   = 'コマンド一覧 / 詳細ヘルプを表示'
        Detail    = '引数なしで有効なコマンド一覧を表示します。コマンド名を指定すると、そのコマンドの構文・引数・使用例など詳細を表示します。'
        Args      = @('[コマンド名] : 詳細を確認したいコマンド名 (省略時は一覧表示)')
        Examples  = @('help', 'help up', 'help test')
        Notes     = @('PowerShell 標準コマンドを指定した場合は標準の Get-Help を呼び出します。')
    }
    'touch' = @{
        Scope     = 'common'
        Signature = 'touch [file ...]'
        Summary   = 'ファイル作成・更新'
        Detail    = '指定したファイルが存在しない場合は空ファイルを作成し、既に存在する場合は更新日時を現在時刻に更新します。'
        Args      = @('[file ...] : 作成または更新するファイル名 (複数指定可)')
        Examples  = @('touch main.c', 'touch a.c b.c')
        Notes     = @('ディレクトリは指定できません。親ディレクトリが存在しない場合は自動作成されます。')
    }
    'build' = @{
        Scope     = 'common'
        Signature = 'build [file]'
        Summary   = 'コンパイル・実行'
        Detail    = 'build.bat を呼び出してソースファイルをコンパイルし、成功後にプログラムを実行して終了コードを表示します。'
        Args      = @('[file] : .c / .cpp / .java などのソースファイル')
        Examples  = @('build main.c', 'build Main.java')
        Notes     = @('コンパイルエラー時は実行されません。')
    }
    'test' = @{
        Scope     = 'common'
        Signature = 'test [file]'
        Summary   = '[名前].test で自動テスト'
        Detail    = '同名の .test ファイルに記述された入力例と期待出力を使ってプログラムを自動テストします。'
        Args      = @('[file] : テスト対象の .c / .cpp / .java ファイル')
        Examples  = @('test main.c', 'test solve.cpp')
        Notes     = @('.test ファイルが存在しない場合は書き方ガイド入りのテンプレートを自動作成します。')
    }
    'delbuild' = @{
        Scope     = 'common'
        Signature = 'delbuild'
        Summary   = '生成物 (.exe / .class) を削除'
        Detail    = 'プロジェクト配下のビルド生成物 (.exe および .class) を一括削除します。'
        Args      = @('(引数なし)')
        Examples  = @('delbuild')
        Notes     = @('.git / .vscode / tools フォルダ配下は削除対象から除外されます。')
    }
    'up' = @{
        Scope     = 'common'
        Signature = 'up [カレントディレクトリのファイル] [up先フォルダ]'
        Summary   = '指定ファイルをサーバーへ転送 (SCP)'
        Detail    = 'プロジェクトルートの up_config.txt を読み込み、カレントディレクトリ内の指定ファイル 1 つをリモートサーバーへ転送します。'
        Args      = @(
            '[カレントディレクトリのファイル] : 現在のフォルダ内にある送信対象ファイル',
            '[up先フォルダ]                   : サーバー側の転送先ディレクトリ'
        )
        Examples  = @('up sample.txt /home/user/dest/', 'up main.c ~/work/')
        Notes     = @(
            '全セットアップ種別で利用可能です。接続先は up_config.txt (HOST/USER/PORT/IDENTITY_FILE/PASSWORD) を使用します。',
            '空白やシェル特殊文字を含むリモートパスは安全のため拒否されます。'
        )
    }
    'upall' = @{
        Scope     = 'common'
        Signature = 'upall [up先フォルダ]'
        Summary   = '.exe 以外の全ファイルを一括転送 (SCP)'
        Detail    = 'up_config.txt の設定を用いて、カレントディレクトリ直下にある拡張子 .exe 以外の全ファイルをそのままサーバーへ一括転送します。'
        Args      = @('[up先フォルダ] : サーバー側の転送先ディレクトリ')
        Examples  = @('upall /home/user/dest/', 'upall ~/work/')
        Notes     = @(
            '全セットアップ種別で利用可能です。.exe (大文字小文字不問) は自動的に除外されます。',
            '対象が 0 件の場合は転送せず終了します。'
        )
    }
    'aisnew' = @{
        Scope     = 'ais'
        Signature = 'aisnew [番号]'
        Summary   = '課題フォルダと ais.config・sample.test を作成'
        Detail    = '指定したクラス番号 (1～2 桁) のフォルダ、ais.config、および test 用の書き方ガイド入り sample.test を作成します。'
        Args      = @('[番号] : 1～2 桁のクラス番号 (省略時は対話入力)')
        Examples  = @('aisnew 1', 'aisnew 12')
        Notes     = @(
            'AIS セットアップ専用コマンドです。',
            'sample.test は既に存在する場合は上書きされません。実際に test する際はソースと同じ名前 (例: main.test) にして使用してください。'
        )
    }
    'submit' = @{
        Scope     = 'ais'
        Signature = 'submit [file]'
        Summary   = '課題を転送して submit ais を実行'
        Detail    = 'カレントディレクトリの ais.config に従いファイルを ~/ais/[クラス]/ へ転送し、サーバー上で submit ais コマンドを実行します。'
        Args      = @('[file] : カレントディレクトリ内の提出ファイル名')
        Examples  = @('submit ex01.c')
        Notes     = @('AIS セットアップ専用コマンドです。info-server または tools\kutup.config を使用します。')
    }
    'atcnew' = @{
        Scope     = 'atc'
        Signature = 'atcnew [番号]'
        Summary   = 'ABC[番号] フォルダと sample.test を作成'
        Detail    = '指定した AtCoder コンテスト番号から ABC[3桁番号] フォルダと test 用の書き方ガイド入り sample.test を作成します。'
        Args      = @('[番号] : 1～3 桁のコンテスト番号')
        Examples  = @('atcnew 487', 'atcnew 99')
        Notes     = @(
            'AtCoder セットアップ専用コマンドです。',
            'sample.test は既に存在する場合は上書きされません。実際に test する際はソースと同じ名前 (例: a.test) にして使用してください。'
        )
    }
}

$global:ProjectEnvModeRegistry = [ordered]@{
    'ais' = @{
        DisplayName     = '大学課題 (AIS)'
        Aliases         = @('univ')
        EnabledCommands = @('aisnew', 'submit')
        Init            = {
            function global:aisnew {
                $names = @(foreach ($a in $args) { $a })
                if ($names.Count -gt 1) {
                    Write-ProjectEnvError '引数が多すぎます。'
                    Write-Host '使用方法: aisnew [クラス番号]'
                    return
                }
                if ($names.Count -eq 1) {
                    $num = [string]$names[0]
                } else {
                    $num = Read-Host 'クラス番号を入力してください (1～2桁の数字)'
                }
                $num = ([string]$num).Trim()
                if ($num -notmatch '^[0-9]{1,2}$') {
                    Write-ProjectEnvError 'クラス番号は1～2桁の数字で指定してください。'
                    return
                }
                $num = $num.PadLeft(2, '0')
                $dir = Join-Path $global:ProjectEnvRoot $num
                try {
                    if (Test-Path -LiteralPath $dir -PathType Leaf) {
                        Write-ProjectEnvError "同名のファイルが存在するため作成できません: $dir"
                        return
                    }
                    [void][System.IO.Directory]::CreateDirectory($dir)
                    $cfg = Join-Path $dir 'ais.config'
                    [System.IO.File]::WriteAllText($cfg, "CLASS=$num`r`n", (New-Object System.Text.UTF8Encoding($false)))
                    Write-Host "[作成しました] $num\ais.config"

                    $tRes = New-ProjectEnvTestTemplateFile -Directory $dir -FileName 'sample.test'
                    if ($tRes.Created) {
                        Write-Host "[作成しました] $num\sample.test (test 書き方ガイド入り)"
                    } else {
                        Write-Host "[維持しました] $num\sample.test (既存ファイルあり)"
                    }
                    Write-Host "課題フォルダへ移動して submit や up で提出・転送できます: cd $dir"
                } catch {
                    Write-ProjectEnvError "課題フォルダを作成できませんでした: $($_.Exception.Message)"
                }
            }

            function global:submit {
                $names = @(foreach ($a in $args) { $a })
                $usage = {
                    Write-Host '使用方法:'
                    Write-Host '  submit [ファイル名]'
                    Write-Host ''
                    Write-Host '例:'
                    Write-Host '  submit ex01.c'
                }
                if ($names.Count -eq 0) { & $usage; return }
                if ($names.Count -gt 1) {
                    Write-ProjectEnvError '引数が多すぎます。submit にはファイルを 1 つだけ指定してください。'
                    & $usage
                    return
                }
                $name = [string]$names[0]
                if ($name.IndexOf('\') -ge 0 -or $name.IndexOf('/') -ge 0) {
                    Write-ProjectEnvError "ファイル名にパス区切り文字は使えません。現在のフォルダにあるファイル名だけを指定してください: $name"
                    return
                }
                if ($name -notmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]*\z') {
                    Write-ProjectEnvError "ファイル名に使用できない文字が含まれています: $name (英数字, _ - . のみ使用できます。先頭は英数字か _ にしてください)"
                    return
                }
                try {
                    $cwd = (Get-Location).ProviderPath
                    $full = Join-Path $cwd $name
                    if (Test-Path -LiteralPath $full -PathType Container) {
                        Write-ProjectEnvError "ディレクトリではなくファイルを指定してください: $name"
                        return
                    }
                    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
                        Write-ProjectEnvError "ファイルが見つかりません: $name"
                        return
                    }
                    $class = Get-ProjectEnvAisClass -Directory $cwd
                    if (-not $class) { return }
                    $base = [System.IO.Path]::GetFileNameWithoutExtension($name)
                    if ([string]::IsNullOrEmpty($base) -or $base -notmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]*\z') {
                        Write-ProjectEnvError "提出名を決定できませんでした: $name"
                        return
                    }
                    $remoteDir = "~/ais/$class/"
                    $remoteCmd = "submit ais $class $base -d $remoteDir"
                    Write-Host "クラス $class へ提出します: $name"
                    $ops = @(
                        @{ Kind = 'scp'; Files = @($full); RemoteDirectory = $remoteDir },
                        @{ Kind = 'ssh'; RemoteCommand = $remoteCmd }
                    )
                    Invoke-ProjectEnvOperations -Operations $ops
                    Write-Host "[完了] $name の提出処理が終了しました。" -ForegroundColor Green
                } catch {
                    Write-ProjectEnvError $_.Exception.Message
                }
            }
        }
    }
    'atc' = @{
        DisplayName     = 'C++ AtCoder'
        Aliases         = @()
        EnabledCommands = @('atcnew')
        Init            = {
            function global:atcnew {
                if ($args.Count -ne 1 -or [string]$args[0] -notmatch '^[0-9]{1,3}$') {
                    Write-Host '使用方法: atcnew [コンテスト番号]  例: atcnew 487'
                    return
                }
                $name = 'ABC' + ([string]$args[0]).PadLeft(3, '0')
                $dir = Join-Path $global:ProjectEnvRoot $name
                try {
                    if (Test-Path -LiteralPath $dir -PathType Leaf) { throw "同名のファイルがあります: $dir" }
                    if (Test-Path -LiteralPath $dir) {
                        Write-Host "[既にあります] $name"
                    } else {
                        [void][IO.Directory]::CreateDirectory($dir)
                        Write-Host "[作成しました] $name"
                    }
                    $tRes = New-ProjectEnvTestTemplateFile -Directory $dir -FileName 'sample.test'
                    if ($tRes.Created) {
                        Write-Host "[作成しました] $name\sample.test (test 書き方ガイド入り)"
                    } else {
                        Write-Host "[維持しました] $name\sample.test (既存ファイルあり)"
                    }
                } catch { Write-ProjectEnvError $_.Exception.Message }
            }
        }
    }
}

function global:Resolve-ProjectEnvModeKey {
    param([string]$RawMode)
    if ([string]::IsNullOrWhiteSpace($RawMode)) { return $null }
    $k = $RawMode.Trim().ToLowerInvariant()
    if ($global:ProjectEnvModeRegistry.Contains($k)) { return $k }
    foreach ($entryKey in $global:ProjectEnvModeRegistry.Keys) {
        $def = $global:ProjectEnvModeRegistry[$entryKey]
        if ($def.Aliases -contains $k) { return $entryKey }
    }
    return $null
}

function global:Get-ProjectEnvEnabledCommands {
    $list = New-Object System.Collections.ArrayList
    foreach ($cmdName in $global:ProjectEnvCommandRegistry.Keys) {
        $meta = $global:ProjectEnvCommandRegistry[$cmdName]
        if ($meta.Scope -eq 'common') {
            [void]$list.Add($cmdName)
        } elseif ($global:ProjectEnvMode -and $global:ProjectEnvModeRegistry.Contains($global:ProjectEnvMode)) {
            if ($global:ProjectEnvModeRegistry[$global:ProjectEnvMode].EnabledCommands -contains $cmdName) {
                [void]$list.Add($cmdName)
            }
        }
    }
    return @($list.ToArray())
}

function global:Initialize-ProjectEnvMode {
    $rawProj = ''
    $modeFile = Join-Path $PSScriptRoot 'mode.config'
    if (Test-Path -LiteralPath $modeFile -PathType Leaf) {
        foreach ($line in [System.IO.File]::ReadAllLines($modeFile)) {
            if ($line -match '^\s*PROJECT\s*=\s*(.+?)\s*$') {
                $rawProj = $matches[1].Trim()
                break
            }
        }
    }
    $resolved = Resolve-ProjectEnvModeKey -RawMode $rawProj
    if (-not $resolved) {
        if ([string]::IsNullOrWhiteSpace($rawProj)) {
            $resolved = 'ais'
        } else {
            Write-Host "[注意] 未知のセットアップ種別 '$rawProj' が mode.config に指定されているため、共通コマンドのみ有効化します。" -ForegroundColor Yellow
            $resolved = ''
        }
    }
    $global:ProjectEnvMode = $resolved
    $global:ProjectEnvAtc = ($resolved -eq 'atc')

    # 廃止コマンドを削除
    foreach ($dep in $global:ProjectEnvDeprecatedCommands.Keys) {
        Remove-Item -LiteralPath "Function:\$dep" -Force -ErrorAction SilentlyContinue
    }

    # 他種別の専用コマンドをすべて削除
    $enabled = Get-ProjectEnvEnabledCommands
    foreach ($cmdName in $global:ProjectEnvCommandRegistry.Keys) {
        if ($enabled -notcontains $cmdName) {
            Remove-Item -LiteralPath "Function:\$cmdName" -Force -ErrorAction SilentlyContinue
        }
    }
    # 非 AIS 環境では ais* で始まる関数を確実に無効化
    if ($global:ProjectEnvMode -ne 'ais') {
        foreach ($fn in @(Get-Command -Name 'ais*' -CommandType Function -ErrorAction SilentlyContinue)) {
            Remove-Item -LiteralPath "Function:\$($fn.Name)" -Force -ErrorAction SilentlyContinue
        }
    }

    # 現在のセットアップ種別を初期化
    if ($global:ProjectEnvMode -and $global:ProjectEnvModeRegistry.Contains($global:ProjectEnvMode)) {
        $init = $global:ProjectEnvModeRegistry[$global:ProjectEnvMode].Init
        if ($init) { & $init }
    }
}

function global:Show-ProjectEnvHelp {
    $modeLabel = '共通のみ'
    if ($global:ProjectEnvMode -and $global:ProjectEnvModeRegistry.Contains($global:ProjectEnvMode)) {
        $modeLabel = $global:ProjectEnvModeRegistry[$global:ProjectEnvMode].DisplayName
    }
    Write-Host '========================================'
    Write-Host " 使用可能なコマンド [$modeLabel]"
    Write-Host '========================================'
    $enabled = Get-ProjectEnvEnabledCommands
    $maxLen = 0
    foreach ($cmdName in $enabled) {
        $sig = [string]$global:ProjectEnvCommandRegistry[$cmdName].Signature
        if ($sig.Length -gt $maxLen) { $maxLen = $sig.Length }
    }
    foreach ($cmdName in $enabled) {
        $meta = $global:ProjectEnvCommandRegistry[$cmdName]
        $pad = ([string]$meta.Signature).PadRight($maxLen)
        Write-Host (" {0} : {1}" -f $pad, $meta.Summary)
    }
    Write-Host '----------------------------------------'
    Write-Host ' 詳細は "help [コマンド名]" で確認できます (例: help up)'
    Write-Host '========================================'
}

function global:Show-ProjectEnvCommandHelp {
    param([string]$Name)
    $key = ([string]$Name).Trim().ToLowerInvariant()
    if (-not $key) { return $false }

    if ($global:ProjectEnvDeprecatedCommands.ContainsKey($key)) {
        Write-Host "[案内] '$key' は$($global:ProjectEnvDeprecatedCommands[$key])" -ForegroundColor Yellow
        return $true
    }

    $matchedKey = $null
    foreach ($rk in $global:ProjectEnvCommandRegistry.Keys) {
        if ($rk -ieq $key) { $matchedKey = $rk; break }
    }

    if (-not $matchedKey) {
        if ($key -like 'ais*' -and $global:ProjectEnvMode -ne 'ais') {
            $curName = '現在の種別'
            if ($global:ProjectEnvMode -and $global:ProjectEnvModeRegistry.Contains($global:ProjectEnvMode)) {
                $curName = $global:ProjectEnvModeRegistry[$global:ProjectEnvMode].DisplayName
            }
            Write-Host "[案内] '$Name' (ais* コマンド) は $curName では利用できません (AIS セットアップ専用です)。" -ForegroundColor Yellow
            return $true
        }
        return $false
    }

    $enabled = Get-ProjectEnvEnabledCommands
    $meta = $global:ProjectEnvCommandRegistry[$matchedKey]
    if ($enabled -notcontains $matchedKey) {
        $ownerLabel = $meta.Scope
        if ($global:ProjectEnvModeRegistry.Contains($meta.Scope)) {
            $ownerLabel = $global:ProjectEnvModeRegistry[$meta.Scope].DisplayName
        }
        $curLabel = '現在のセットアップ種別'
        if ($global:ProjectEnvMode -and $global:ProjectEnvModeRegistry.Contains($global:ProjectEnvMode)) {
            $curLabel = $global:ProjectEnvModeRegistry[$global:ProjectEnvMode].DisplayName
        }
        Write-Host "[案内] '$matchedKey' は $curLabel では利用できません ($ownerLabel セットアップ専用です)。" -ForegroundColor Yellow
        return $true
    }

    Write-Host '========================================'
    Write-Host " コマンド詳細: $matchedKey"
    Write-Host '========================================'
    Write-Host " 概要 : $($meta.Summary)"
    Write-Host " 構文 : $($meta.Signature)"
    Write-Host " 説明 : $($meta.Detail)"
    if ($meta.Args -and $meta.Args.Count -gt 0) {
        Write-Host ' 引数 / オプション:'
        foreach ($ar in $meta.Args) { Write-Host "   $ar" }
    }
    if ($meta.Examples -and $meta.Examples.Count -gt 0) {
        Write-Host ' 使用例:'
        foreach ($ex in $meta.Examples) { Write-Host "   $ex" }
    }
    if ($meta.Notes -and $meta.Notes.Count -gt 0) {
        Write-Host ' 補足:'
        foreach ($nt in $meta.Notes) { Write-Host "   - $nt" }
    }
    Write-Host '========================================'
    return $true
}

function global:help {
    if ($args.Count -eq 0) {
        Show-ProjectEnvHelp
        return
    }
    if ($args.Count -eq 1) {
        if (Show-ProjectEnvCommandHelp -Name ([string]$args[0])) {
            return
        }
    }
    Get-Help @args
}

function global:Test-ProjectEnvUpdate {
    # プロジェクトでターミナルを開いたときの更新確認（失敗しても何も表示しない）
    $version = '__SETUP_VERSION__'
    $repo = '__SETUP_REPO__'
    $setup = Join-Path $global:ProjectEnvRoot '__SETUP_FILE__'
    if (-not $repo -or $global:ProjectEnvUpdateChecked) { return }
    $global:ProjectEnvUpdateChecked = $true
    try {
        # タスク実行などの対話できないターミナルでは確認しない
        $cl = @([Environment]::GetCommandLineArgs())
        if (-not [Environment]::UserInteractive -or @($cl -match '^-noni').Count) { return }
        if (@($cl -match '^-(c|command|f|file|e|ec|encodedcommand)$').Count -and -not @($cl -match '^-noe').Count) { return }

        # GitHub への問い合わせ結果は 10 分間使い回す
        $cache = Join-Path ([IO.Path]::GetTempPath()) ('project-env-update-' + ($repo -replace '[^A-Za-z0-9._-]', '_') + '.txt')
        if ((Test-Path -LiteralPath $cache) -and (Get-Item -LiteralPath $cache).LastWriteTime -gt (Get-Date).AddMinutes(-10)) {
            $tag = [IO.File]::ReadAllText($cache).Trim()
        } else {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -Headers @{ 'User-Agent' = 'project-env' } -TimeoutSec 3
            $tag = [string]$rel.tag_name
            [IO.File]::WriteAllText($cache, $tag)
        }
        # プレリリース等の非標準タグは [version] 変換に失敗するため先に形式を確認する
        $v = @()
        foreach ($t in @($tag, $version)) {
            $norm = ([string]$t).Trim() -replace '^[vV]', '' -replace '_', '.'
            if ($norm -notmatch '^\d+(\.\d+){0,3}$') { return }
            $p = @($norm.Split('.'))
            while ($p.Count -lt 4) { $p += '0' }
            $v += [version]($p -join '.')
        }
        if ($v[0] -le $v[1]) { return }

        Write-Host "[更新] 新しいバージョン $tag があります (現在 v$version)" -ForegroundColor Cyan
        if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) {
            Write-Host '最新の setup をダウンロードして実行してください。'
            return
        }
        if ((Read-Host '今すぐ更新しますか？ (y/N)') -match '^[yY]') {
            Start-Process -FilePath $setup -WorkingDirectory $global:ProjectEnvRoot
            Write-Host '更新が終わったら、ターミナルを開き直してください。'
        }
    } catch { }
}

Initialize-ProjectEnvMode
Write-Host 'コマンドの詳細は help と入力してください。'
Test-ProjectEnvUpdate
'@

# install-profile.ps1: ローダー本体は文字列配列で持つ (here-string の入れ子を避けるため)。
# ローダー内では ' を使わず " を使うこと。
$profileInstaller = @'
# project-env profile installer : setup_v7.bat により自動生成されたファイルです
$ErrorActionPreference = 'Stop'
$startMarker = '# project-env-loader'
$endMarker = '# end project-env-loader'

$loaderLines = @(
'# project-env-loader',
'if (-not (Get-Variable -Name ProjectEnvOrigPrompt -Scope Global -ErrorAction SilentlyContinue)) {',
'    $global:ProjectEnvOrigPrompt = (Get-Command prompt -CommandType Function -ErrorAction SilentlyContinue).ScriptBlock',
'}',
'function global:ProjectEnvLoad {',
'    try {',
'        if ($PWD.Provider.Name -ne "FileSystem") { return }',
'        $d = Get-Item -LiteralPath $PWD.ProviderPath -ErrorAction Stop',
'        while ($d) {',
'            $f = Join-Path $d.FullName "tools\env.ps1"',
'            if (Test-Path -LiteralPath $f -PathType Leaf) {',
'                $key = $f + "|" + (Get-Item -LiteralPath $f).LastWriteTimeUtc.Ticks',
'                if ($global:ProjectEnvLoadedKey -ne $key) {',
'                    $global:ProjectEnvLoadedKey = $key',
'                    . $f',
'                }',
'                return',
'            }',
'            $d = $d.Parent',
'        }',
'    } catch {',
'        Write-Host ("[project-env] " + $_.Exception.Message) -ForegroundColor Yellow',
'    }',
'}',
'function global:prompt {',
'    $null = ProjectEnvLoad',
'    if ($global:ProjectEnvOrigPrompt) { & $global:ProjectEnvOrigPrompt }',
'    else { "PS " + $executionContext.SessionState.Path.CurrentLocation + (">" * ($nestedPromptLevel + 1)) + " " }',
'}',
'ProjectEnvLoad',
'# end project-env-loader'
)
$block = $loaderLines -join "`r`n"

function Read-ProfileText {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $enc = New-Object System.Text.UTF8Encoding($true)
        return [pscustomobject]@{ Text = $enc.GetString($bytes, 3, $bytes.Length - 3); Encoding = $enc }
    }
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $enc = New-Object System.Text.UnicodeEncoding($false, $true)
        return [pscustomobject]@{ Text = $enc.GetString($bytes, 2, $bytes.Length - 2); Encoding = $enc }
    }
    try {
        $strict = New-Object System.Text.UTF8Encoding($false, $true)
        $text = $strict.GetString($bytes)
        return [pscustomobject]@{ Text = $text; Encoding = (New-Object System.Text.UTF8Encoding($false)) }
    } catch {
        $enc = [System.Text.Encoding]::Default
        return [pscustomobject]@{ Text = $enc.GetString($bytes); Encoding = $enc }
    }
}

$shell = 'Windows PowerShell'
if ($PSVersionTable.PSEdition -eq 'Core') { $shell = 'PowerShell 7' }
Write-Host "--- $shell のプロファイルを設定します ---"

try {
    $mp = [string](Get-ExecutionPolicy -Scope MachinePolicy)
    $up = [string](Get-ExecutionPolicy -Scope UserPolicy)
    $cu = [string](Get-ExecutionPolicy -Scope CurrentUser)
    $lm = [string](Get-ExecutionPolicy -Scope LocalMachine)
    if ($mp -ne 'Undefined' -or $up -ne 'Undefined') {
        if ($mp -eq 'Restricted' -or $mp -eq 'AllSigned' -or $up -eq 'Restricted' -or $up -eq 'AllSigned') {
            Write-Warning 'グループポリシーの実行ポリシーにより、プロファイルが読み込まれない可能性があります。'
        }
    } elseif ($cu -eq 'Restricted' -or ($cu -eq 'Undefined' -and ($lm -eq 'Restricted' -or ($lm -eq 'Undefined' -and $PSVersionTable.PSEdition -ne 'Core')))) {
        try { Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force -ErrorAction SilentlyContinue } catch { }
        if ([string](Get-ExecutionPolicy -Scope CurrentUser) -eq 'RemoteSigned') {
            Write-Host '[設定しました] 実行ポリシー (CurrentUser) を RemoteSigned にしました (プロファイルを読み込むため)'
        } else {
            Write-Warning '実行ポリシーを変更できませんでした。Restricted のままだとプロファイルが読み込まれません。'
        }
    } elseif ($cu -eq 'AllSigned') {
        Write-Warning '実行ポリシーが AllSigned のため、プロファイルが読み込まれない可能性があります。'
    }
} catch {
    Write-Warning "実行ポリシーを確認できませんでした: $($_.Exception.Message)"
}

$profilePath = $PROFILE
$profileDir = Split-Path -Parent $profilePath
if (-not (Test-Path -LiteralPath $profileDir -PathType Container)) {
    [void][System.IO.Directory]::CreateDirectory($profileDir)
}

if (-not (Test-Path -LiteralPath $profilePath -PathType Leaf)) {
    [System.IO.File]::WriteAllText($profilePath, $block + "`r`n", (New-Object System.Text.UTF8Encoding($true)))
    Write-Host "[登録しました] $profilePath"
    return
}

$info = Read-ProfileText -Path $profilePath
$text = $info.Text
$newText = $null
$start = $text.IndexOf($startMarker)

if ($start -ge 0) {
    $endIdx = $text.IndexOf($endMarker, $start)
    if ($endIdx -ge 0) {
        $endAll = $endIdx + $endMarker.Length
        $newText = $text.Substring(0, $start) + $block + $text.Substring($endAll)
    } else {
        $m = [regex]::Match($text, '# project-env-loader\r?\n\$d = Get-Item -LiteralPath \$PWD\.Path\r?\nwhile \(\$d\) \{[\s\S]*?\r?\n\}')
        if ($m.Success) {
            $newText = $text.Substring(0, $m.Index) + $block + $text.Substring($m.Index + $m.Length)
        } else {
            throw "古い形式のローダーを自動で置き換えられませんでした。$profilePath から '# project-env-loader' で始まる古い部分を手動で削除し、setup_v7.bat を再実行してください。"
        }
    }
} else {
    $sep = ''
    if ($text.Length -gt 0 -and -not ($text.EndsWith("`n"))) { $sep = "`r`n" }
    $newText = $text + $sep + "`r`n" + $block + "`r`n"
}

if ($newText -ceq $text) {
    Write-Host "[変更なし] $profilePath (登録済み)"
} else {
    [System.IO.File]::WriteAllText($profilePath, $newText, $info.Encoding)
    Write-Host "[登録しました] $profilePath"
}
'@

# ----------------------------------------------------------------------
#  セットアップ種別定義 (将来の種別追加時はここへエントリを追加)
# ----------------------------------------------------------------------

$projectTypes = [ordered]@{
    'ais' = [ordered]@{
        Choice               = '1'
        Label                = '大学課題 (ais)'
        Aliases              = @('univ')
        AllowForJava         = $true
        ManagedConfigs       = @('tools\kutup.config')
        DynamicDirPattern    = '^\d{2}$'
        DynamicConfigName    = 'ais.config'
        InitAction           = {
            param([string]$RootPath)
            # AIS (submit) 用設定ファイルは既存なら上書きしない
            $kutupConfig = Join-Path $RootPath 'tools\kutup.config'
            if (Test-Path -LiteralPath $kutupConfig) {
                Write-Host '[保護しました] tools\kutup.config (既存の内容を維持)'
            } else {
                $cfgLines = @(
                    '# kutup.config : 学内サーバー (ex.kut.jp) への AIS 課題提出 (submit) 用の接続設定です。# で始まる行は無視されます。',
                    '#',
                    '# submit コマンドは、まず ~/.ssh/config の info-server (公開鍵認証) で接続を試みます。',
                    '# このファイルは、info-server で接続できなかったときのフォールバック (USER@ex.kut.jp) にだけ使われます。',
                    '# (共通転送コマンド up / upall にはプロジェクトルートの up_config.txt を使用してください)',
                    '#',
                    '# USER     : サーバーのユーザー名 (フォールバック時に必須)。例: USER=aiueo',
                    '# PASSWORD : パスワード。空欄のままなら、提出のたびに手入力します。',
                    '#            書いておくと自動入力されます (OpenSSH 8.4 以降)。',
                    '#',
                    '# 書き方: = の後ろにそのまま書いてください (引用符や余計な空白は不要です)。',
                    '# 注意  : PASSWORD は平文で保存されます。他人に見せたり、GitHub などへ上げたりしないでください。',
                    '#         パスワードに " (二重引用符) が含まれていると自動入力できません。',
                    '# 初回  : 先に PowerShell で  ssh ユーザー名@ex.kut.jp  を実行し、yes と答えてホスト鍵を承認してください。',
                    '',
                    'USER=',
                    'PASSWORD='
                )
                [System.IO.File]::WriteAllText($kutupConfig, (($cfgLines -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
                Write-Host '[作成しました] tools\kutup.config (submit でフォールバック接続する場合のみ編集してください)'
            }
        }
    }
    'atc' = [ordered]@{
        Choice               = '2'
        Label                = 'C++ AtCoder (atc)'
        Aliases              = @()
        AllowForJava         = $false
        ManagedConfigs       = @()
        DynamicDirPattern    = ''
        DynamicConfigName    = ''
        InitAction           = { param([string]$RootPath) }
    }
}

function Resolve-SetupProjectKey {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return $null }
    $k = $Raw.Trim().ToLowerInvariant()
    if ($projectTypes.Contains($k)) { return $k }
    foreach ($tk in $projectTypes.Keys) {
        if ($projectTypes[$tk].Aliases -contains $k) { return $tk }
    }
    return $null
}

function Get-ProjectTypeConfigPaths {
    param([string]$RootPath, $TypeDef)
    $paths = New-Object System.Collections.ArrayList
    foreach ($rel in $TypeDef.ManagedConfigs) {
        [void]$paths.Add((Join-Path $RootPath $rel))
    }
    if ($TypeDef.DynamicDirPattern -and $TypeDef.DynamicConfigName) {
        foreach ($d in @(Get-ChildItem -LiteralPath $RootPath -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $TypeDef.DynamicDirPattern })) {
            [void]$paths.Add((Join-Path $d.FullName $TypeDef.DynamicConfigName))
        }
    }
    return @($paths.ToArray())
}

# ---------- 不要ファイルの掃除 ----------
function Remove-ToRecycleBin {
    param([IO.FileSystemInfo]$Item)
    Add-Type -AssemblyName Microsoft.VisualBasic
    if ($Item.PSIsContainer) {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($Item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
    } else {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($Item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
    }
}

function Remove-Leftovers {
    # セットアップが作るもの・ソースのフォルダ・git・実行中の setup 以外をごみ箱へ移す
    param([string]$RootPath, [string]$Self)
    $special = @($env:USERPROFILE, [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'))
    if ($env:USERPROFILE) { $special += Join-Path $env:USERPROFILE 'Downloads' }
    $norm = $RootPath.TrimEnd('\', '/')
    if ($norm -eq [IO.Path]::GetPathRoot($RootPath).TrimEnd('\', '/') -or @($special | Where-Object { $_ -and $_.TrimEnd('\', '/') -eq $norm }).Count) {
        Write-Host "[掃除を中止] この場所では削除しません: $RootPath" -ForegroundColor Yellow
        return
    }
    $keep = @{
        ''        = @('.vscode', 'tools', '.git', '.gitignore', '.gitattributes', 'build.bat', '.clang-format', 'up_config.txt', [IO.Path]::GetFileName($Self))
        '.vscode' = @('settings.json', 'extensions.json')
        'tools'   = @('env.ps1', 'install-profile.ps1', 'mode.config', 'kutup.config', 'kutup.config.disabled')
    }
    foreach ($rel in @('', '.vscode', 'tools')) {
        $dir = $RootPath
        if ($rel) { $dir = Join-Path $RootPath $rel }
        foreach ($item in @(Get-ChildItem -LiteralPath $dir -Force)) {
            if ($keep[$rel] -contains $item.Name) { continue }
            # ソースのフォルダ (01, 02, ... / ABC487 など) は中身ごと残す
            if (-not $rel -and $item.PSIsContainer -and $item.Name -match '^(\d{1,3}|ABC\d{3})$') { continue }
            $label = $item.Name
            if ($rel) { $label = Join-Path $rel $item.Name }
            try {
                Remove-ToRecycleBin $item
                Write-Host "[ごみ箱へ移動] $label"
            } catch {
                Write-Host "[警告] 移動できませんでした: $label ($($_.Exception.Message))" -ForegroundColor Yellow
            }
        }
    }
}

# ----------------------------------------------------------------------
#  セットアップ本処理
# ----------------------------------------------------------------------
try {
    if ([string]::IsNullOrWhiteSpace($Root)) { throw 'プロジェクトルートを特定できませんでした。' }
    $Root = $Root.TrimEnd('\')
    if ($Root.EndsWith(':')) { $Root = $Root + '\' }
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { throw "プロジェクトルートが見つかりません: $Root" }
    Set-Location -LiteralPath $Root
    Write-Host "プロジェクトルート: $Root"
    Write-Host ''

    $modePath = Join-Path $Root 'tools\mode.config'
    # 掃除するのは、前回セットアップ済みのフォルダだけ
    $wasProject = Test-Path -LiteralPath $modePath -PathType Leaf
    $defLang = '1'
    $defProjKey = 'ais'
    if (Test-Path -LiteralPath $modePath) {
        foreach ($l in [IO.File]::ReadAllLines($modePath)) {
            if ($l -match '^LANG=([123])$') { $defLang = $matches[1] }
            if ($l -match '^PROJECT=(.+)$') {
                $resolvedDef = Resolve-SetupProjectKey $matches[1]
                if ($resolvedDef) { $defProjKey = $resolvedDef }
            }
        }
    }
    # 自動更新で起動した場合は、前回の設定をそのまま使う
    $script:IsUpdate = ($env:SETUP_UPDATE -eq '1') -and $wasProject
    if ($script:IsUpdate) {
        Write-Host '[更新] 現在のセットアップ設定を引き継ぎます'
        $lang = $defLang
    } else {
        $lang = Read-Choice '対象  1: C/C++  2: Java  3: 両方' @('1', '2', '3') $defLang
    }

    $availKeys = New-Object System.Collections.ArrayList
    foreach ($tk in $projectTypes.Keys) {
        $td = $projectTypes[$tk]
        if ($lang -eq '2' -and -not $td.AllowForJava) { continue }
        [void]$availKeys.Add($tk)
    }

    if ($availKeys.Count -eq 1) {
        $selectedProject = [string]$availKeys[0]
    } else {
        $promptParts = @()
        $validChoices = @()
        $choiceToKey = @{}
        $defChoice = $projectTypes[$availKeys[0]].Choice
        foreach ($tk in $availKeys) {
            $td = $projectTypes[$tk]
            $promptParts += "$($td.Choice): $($td.Label)"
            $validChoices += $td.Choice
            $choiceToKey[$td.Choice] = $tk
            if ($tk -eq $defProjKey) { $defChoice = $td.Choice }
        }
        $picked = $defChoice
        if (-not $script:IsUpdate) { $picked = Read-Choice ('種類  ' + ($promptParts -join '  ')) $validChoices $defChoice }
        $selectedProject = $choiceToKey[$picked]
    }

    if ($lang -ne '2') { Invoke-Step 'C/C++ ツールチェーン' { Install-CToolchain } }
    if ($lang -ne '1') { Invoke-Step 'Java' { Install-Java } }
    Write-Host ''

    $clangExe = Find-ClangFormat
    if ($clangExe) {
        Write-Host "clang-format: $clangExe"
    } else {
        $clangExe = 'clang-format'
        Write-Host '[警告] clang-format.exe が見つかりませんでした。C/C++ 拡張機能 (ms-vscode.cpptools) を入れて VS Code を一度開いたあと、setup_v7.bat を再実行してください。' -ForegroundColor Yellow
    }
    $settingsJson = $settingsJson.Replace('__CLANG_FORMAT_EXE__', $clangExe.Replace('\', '\\'))
    Write-Host ''

    try { [void]($settingsJson | ConvertFrom-Json) } catch { throw ".vscode\settings.json の JSON が不正です: $($_.Exception.Message)" }
    try { [void]($extensionsJson | ConvertFrom-Json) } catch { throw ".vscode\extensions.json の JSON が不正です: $($_.Exception.Message)" }
    $envScript = $envScript.Replace('__SETUP_VERSION__', $env:SETUP_VERSION)
    $envScript = $envScript.Replace('__SETUP_REPO__', ([string]$env:SETUP_REPO).Replace("'", "''"))
    $envScript = $envScript.Replace('__SETUP_FILE__', [IO.Path]::GetFileName($env:SETUP_SELF).Replace("'", "''"))
    Test-PowerShellSyntax -Text $envScript -Label 'tools\env.ps1'
    Test-PowerShellSyntax -Text $profileInstaller -Label 'tools\install-profile.ps1'

    foreach ($d in @('.vscode', 'tools')) {
        $p = Join-Path $Root $d
        if (-not (Test-Path -LiteralPath $p -PathType Container)) { [void][System.IO.Directory]::CreateDirectory($p) }
    }

    Write-ManagedFile -RelPath '.vscode\settings.json' -Content $settingsJson -Bom $false
    Write-ManagedFile -RelPath '.vscode\extensions.json' -Content $extensionsJson -Bom $false
    Write-ManagedFile -RelPath 'build.bat' -Content $buildBat -Bom $false
    Write-ManagedFile -RelPath 'tools\env.ps1' -Content $envScript -Bom $true
    Write-ManagedFile -RelPath 'tools\install-profile.ps1' -Content $profileInstaller -Bom $true
    Write-ManagedFile -RelPath '.clang-format' -Content $clangFormat -Bom $false
    Write-ManagedFile -RelPath 'tools\mode.config' -Content "LANG=$lang`nPROJECT=$selectedProject`n" -Bom $false

    # 全セットアップ共通: up_config.txt (既存なら上書きせず保護)
    $upConfigPath = Join-Path $Root 'up_config.txt'
    if (Test-Path -LiteralPath $upConfigPath -PathType Leaf) {
        Write-Host '[保護しました] up_config.txt (既存の内容を維持)'
    } else {
        $upLines = @(
            '# up_config.txt : up / upall コマンド用のサーバー接続設定です。# で始まる行はコメントとして無視されます。',
            '#',
            '# 必須項目:',
            '#   HOST : 接続先サーバーのホスト名または IP アドレス (SERVER= も使用可)',
            '#   USER : SSH ログイン用のユーザー名',
            '#',
            '# 任意項目:',
            '#   PORT          : SSH ポート番号 (省略時は 22)',
            '#   IDENTITY_FILE : 公開鍵認証で使う秘密鍵ファイルのパス (例: ~/.ssh/id_ed25519)',
            '#                   空欄の場合は SSH エージェントや ~/.ssh の既定鍵が使われます。',
            '#   PASSWORD      : パスワード (空欄なら公開鍵認証、または接続時に手入力します)',
            '#',
            '# 書き方: KEY=VALUE の形式で書いてください (前後の空白は無視されます)。',
            '# 注意  : PASSWORD は平文で保存されます。可能な限り公開鍵認証 (IDENTITY_FILE または SSH エージェント) を',
            '#         利用し、このファイルを他人と共有したり GitHub 等へ公開したりしないでください。',
            '',
            'HOST=',
            'USER=',
            'PORT=22',
            'IDENTITY_FILE=',
            'PASSWORD='
        )
        [System.IO.File]::WriteAllText($upConfigPath, (($upLines -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
        Write-Host '[作成しました] up_config.txt (HOST / USER などの接続先を編集してください)'
    }

    # 種別ごとの設定ファイル退避 (.disabled) と復元、および固有初期化処理
    foreach ($tk in $projectTypes.Keys) {
        $td = $projectTypes[$tk]
        $isSelected = ($tk -eq $selectedProject)
        $cfgPaths = Get-ProjectTypeConfigPaths -RootPath $Root -TypeDef $td
        foreach ($c in $cfgPaths) {
            if ($isSelected) { $from = "$c.disabled"; $to = $c } else { $from = $c; $to = "$c.disabled" }
            if ((Test-Path -LiteralPath $from) -and -not (Test-Path -LiteralPath $to)) {
                Move-Item -LiteralPath $from -Destination $to
                Write-Host "[移動] $from -> $([IO.Path]::GetFileName($to))"
            } elseif (-not $isSelected -and (Test-Path -LiteralPath $from)) {
                Write-Host "[注意] 退避先が既にあるため残しました: $from" -ForegroundColor Yellow
            }
        }
    }
    $selectedTypeDef = $projectTypes[$selectedProject]
    if ($selectedTypeDef.InitAction) {
        & $selectedTypeDef.InitAction $Root
    }

    Invoke-Step 'VS Code スニペット' {
        $snip = Join-Path $env:APPDATA 'Code\User\snippets'
        Add-Snippet (Join-Path $snip 'cpp.json') 'AtCoder Tempmlate' $cppSnippet
        Add-Snippet (Join-Path $snip 'c.json') 'C Minimal Template' $cSnippet
    }

    # PowerShell プロファイルへの登録 (Windows PowerShell は必須、PowerShell 7 は入っていれば登録)
    Write-Host ''
    $installer = Join-Path $Root 'tools\install-profile.ps1'
    $hosts = New-Object System.Collections.ArrayList
    $winPs = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $winPs)) {
        $cmd = Get-Command powershell.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { $winPs = $cmd.Source } else { $winPs = $null }
    }
    $pwshCmd = Get-Command pwsh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pwshCmd) { [void]$hosts.Add($pwshCmd.Source) }
    if ($winPs) { [void]$hosts.Add($winPs) }
    if ($hosts.Count -eq 0) { throw 'PowerShell が見つからないため、プロファイルを登録できません。' }

    $okCount = 0
    foreach ($h in $hosts) {
        & $h -NoLogo -NoProfile -ExecutionPolicy Bypass -File $installer
        if ($LASTEXITCODE -eq 0) {
            $okCount++
        } else {
            Write-Host "[エラー] プロファイル登録に失敗しました: $h" -ForegroundColor Red
            $script:HadError = $true
        }
    }
    if ($okCount -eq 0) { throw 'どの PowerShell にもプロファイルを登録できませんでした。' }

    if ($wasProject -and -not $script:HadError) {
        Write-Host ''
        Remove-Leftovers -RootPath $Root -Self $env:SETUP_SELF
    }
}
catch {
    Write-Host ''
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    $script:HadError = $true
}

if ($script:HadError) {
    $global:SetupExitCode = 1
} else {
    $global:SetupExitCode = 0
}