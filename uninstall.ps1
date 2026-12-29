# ============================================================
#  Dominions 4 日本語化パッチ アンインストールスクリプト (uninstall.ps1)
#
#  このスクリプトが行うこと:
#    1. Dominions 4 のインストールフォルダを自動検出
#    2. バックアップ (*.bak-jp) から Dominions4.exe / data\smallfont.trs を復旧
#    3. %APPDATA%\Dominions4\mods から翻訳MOD 4本を削除
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$MOD_FILES = @('10_JP_Spells.dm', '11_JP_Units.dm', '12_JP_Items.dm', '13_JP_Nations.dm')

function Write-Info($msg) { Write-Host $msg }
function Write-Ok($msg)   { Write-Host $msg -ForegroundColor Green }
function Write-Warn($msg) { Write-Host $msg -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host $msg -ForegroundColor Red }

function Find-GameDir {
    $steamRoots = @()
    $regKeys = @(
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam'; Name = 'InstallPath' },
        @{ Path = 'HKLM:\SOFTWARE\Valve\Steam';            Name = 'InstallPath' },
        @{ Path = 'HKCU:\SOFTWARE\Valve\Steam';            Name = 'SteamPath' },
        @{ Path = 'HKCU:\SOFTWARE\Valve\Steam';            Name = 'InstallPath' }
    )
    foreach ($k in $regKeys) {
        try {
            $v = (Get-ItemProperty -Path $k.Path -Name $k.Name -ErrorAction Stop).($k.Name)
            if ($v -and (Test-Path $v) -and ($steamRoots -notcontains $v)) { $steamRoots += $v }
        } catch { }
    }
    $candidates = @()
    foreach ($root in $steamRoots) {
        $candidates += (Join-Path $root 'steamapps\common\Dominions4')
        $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            $text = Get-Content $vdf -Raw
            foreach ($m in [regex]::Matches($text, '"path"\s+"([^"]+)"')) {
                $lib = $m.Groups[1].Value -replace '\\\\', '\'
                $candidates += (Join-Path $lib 'steamapps\common\Dominions4')
            }
        }
    }
    $candidates += 'C:\Program Files (x86)\Steam\steamapps\common\Dominions4'
    $candidates += 'C:\Program Files\Steam\steamapps\common\Dominions4'
    $candidates += 'D:\SteamLibrary\steamapps\common\Dominions4'
    $candidates += 'D:\Steam\steamapps\common\Dominions4'
    foreach ($c in $candidates) {
        if ($c -and (Test-Path (Join-Path $c 'Dominions4.exe'))) { return $c }
    }
    return $null
}

function Restore-File($targetPath, $label) {
    $bak = $targetPath + '.bak-jp'
    if (Test-Path $bak) {
        Copy-Item $bak $targetPath -Force
        Remove-Item $bak -Force
        Write-Ok "  $label を元の状態に復旧しました。"
        return $true
    }
    Write-Info "  $label のバックアップが見つかりませんでした (復旧不要、または既に復旧済みです)。"
    return $false
}

# ---------------- メイン処理 ----------------
Write-Host ''
Write-Host '============================================================'
Write-Host '  Dominions 4 日本語化パッチ アンインストーラ (v1.0)'
Write-Host '============================================================'
Write-Host ''

try {
    if (Get-Process -Name 'Dominions4' -ErrorAction SilentlyContinue) {
        throw 'Dominions 4 が起動中です。ゲームを終了してから、もう一度実行してください。'
    }

    Write-Info 'Dominions 4 のインストールフォルダを探しています...'
    $gameDir = Find-GameDir
    if (-not $gameDir) {
        Write-Warn '自動で見つかりませんでした。'
        $answer = Read-Host 'Dominions4.exe のあるフォルダのパスを貼り付けて Enter を押してください'
        $answer = $answer.Trim().Trim('"')
        if ($answer -and (Test-Path (Join-Path $answer 'Dominions4.exe'))) {
            $gameDir = $answer
        }
    }
    if (-not $gameDir) {
        throw 'Dominions 4 のインストールフォルダが特定できませんでした。中止します。'
    }
    Write-Ok "見つかりました: $gameDir"
    Write-Host ''

    Write-Info 'バックアップから復旧しています...'
    $restoredExe  = Restore-File (Join-Path $gameDir 'Dominions4.exe') 'Dominions4.exe'
    $restoredFont = Restore-File (Join-Path $gameDir 'data\smallfont.trs') 'smallfont.trs (フォント)'

    Write-Host ''
    Write-Info '翻訳MODを削除しています...'
    $modsDst = Join-Path $env:APPDATA 'Dominions4\mods'
    $removedMods = 0
    foreach ($f in $MOD_FILES) {
        $p = Join-Path $modsDst $f
        if (Test-Path $p) {
            Remove-Item $p -Force
            Write-Info "  削除しました: $f"
            $removedMods++
        }
    }
    if ($removedMods -eq 0) {
        Write-Info '  削除対象の翻訳MODは見つかりませんでした。'
    }

    Write-Host ''
    Write-Host '============================================================'
    if ($restoredExe -or $restoredFont -or ($removedMods -gt 0)) {
        Write-Ok '  日本語化パッチのアンインストールが完了しました。'
    } else {
        Write-Warn '  復旧・削除できる対象がありませんでした。'
        Write-Host '  日本語化パッチは適用されていないか、既にアンインストール済みのようです。'
        Write-Host '  確実に元の状態へ戻したい場合は、Steam のライブラリで Dominions 4 を'
        Write-Host '  右クリック → プロパティ → インストール済みファイル →'
        Write-Host '  「ゲームファイルの整合性を確認」を実行してください。'
    }
    Write-Host '============================================================'
    Write-Host ''
} catch {
    Write-Host ''
    Write-Err 'エラーが発生したため、中止しました。'
    Write-Err $_.Exception.Message
    Write-Host ''
}
