# ============================================================
#  Dominions 4 日本語化パッチ 適用スクリプト (apply_patch.ps1)
#  対応バージョン: Steam Windows版 Dominions 4 v4.35 のみ
#
#  このスクリプトが行うこと:
#    1. Dominions 4 のインストールフォルダを自動検出
#    2. Dominions4.exe / data\smallfont.trs のバージョン確認 (SHA-256)
#    3. 元ファイルを *.bak-jp としてバックアップ (既存のバックアップは上書きしません)
#    4. 差分パッチ (exe_patch.json / font_patch.json) を適用し、結果を検証
#    5. 翻訳MOD 4本を %APPDATA%\Dominions4\mods へコピー
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$MOD_FILES = @('10_JP_Spells.dm', '11_JP_Units.dm', '12_JP_Items.dm', '13_JP_Nations.dm')

function Write-Info($msg) { Write-Host $msg }
function Write-Ok($msg)   { Write-Host $msg -ForegroundColor Green }
function Write-Warn($msg) { Write-Host $msg -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host $msg -ForegroundColor Red }

function Get-Sha256File($path) {
    return (Get-FileHash -Algorithm SHA256 -Path $path).Hash.ToLower()
}

function Get-Sha256Bytes([byte[]]$bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLower()
    } finally {
        $sha.Dispose()
    }
}

function Expand-RawDeflate([byte[]]$data) {
    # パッチデータは raw DEFLATE (zlibヘッダなし) で圧縮されています
    $inMs = New-Object System.IO.MemoryStream(, $data)
    $deflate = New-Object System.IO.Compression.DeflateStream($inMs, [System.IO.Compression.CompressionMode]::Decompress)
    $outMs = New-Object System.IO.MemoryStream
    try {
        $deflate.CopyTo($outMs)
        return $outMs.ToArray()
    } finally {
        $deflate.Dispose()
        $inMs.Dispose()
        $outMs.Dispose()
    }
}

function Apply-PatchData([byte[]]$baseBytes, $patch) {
    # make_patches.py のドキュメントにある適用アルゴリズムと同一の手順です
    $buf = New-Object byte[] ([int]$patch.final_size)
    $copyLen = [Math]::Min($baseBytes.Length, [int]$patch.final_size)
    [Array]::Copy($baseBytes, 0, $buf, 0, $copyLen)
    foreach ($run in $patch.runs) {
        $raw = Expand-RawDeflate ([Convert]::FromBase64String($run.data_b64))
        if ($raw.Length -ne [int]$run.length) {
            throw 'パッチデータが壊れているようです (run length mismatch)。'
        }
        [Array]::Copy($raw, 0, $buf, [int]$run.offset, $raw.Length)
    }
    return $buf
}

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

function Get-TargetState($targetPath, $patch) {
    # 'base' = パッチ適用前 / 'final' = 適用済み / 'unknown' = 未対応バージョン
    $h = Get-Sha256File $targetPath
    if ($h -eq $patch.base_sha256)  { return 'base' }
    if ($h -eq $patch.final_sha256) { return 'final' }
    return 'unknown'
}

function Invoke-PatchFile($targetPath, $patch, $label) {
    $baseBytes = [System.IO.File]::ReadAllBytes($targetPath)
    if ((Get-Sha256Bytes $baseBytes) -ne $patch.base_sha256) {
        throw "$label の内容が想定と異なります。中止しました。"
    }
    $result = Apply-PatchData $baseBytes $patch
    if ((Get-Sha256Bytes $result) -ne $patch.final_sha256) {
        throw "$label へのパッチ適用結果の検証に失敗しました。ファイルは書き換えていません。"
    }
    $bak = $targetPath + '.bak-jp'
    if (-not (Test-Path $bak)) {
        Copy-Item $targetPath $bak
        Write-Info "  バックアップを作成しました: $bak"
    } else {
        Write-Info "  既存のバックアップを保持します: $bak"
    }
    [System.IO.File]::WriteAllBytes($targetPath, $result)
    Write-Ok "  $label にパッチを適用しました。"
}

# ---------------- メイン処理 ----------------
Write-Host ''
Write-Host '============================================================'
Write-Host '  Dominions 4 日本語化パッチ インストーラ (v1.0)'
Write-Host '  対応バージョン: Steam Windows版 Dominions 4 v4.35'
Write-Host '============================================================'
Write-Host ''

try {
    if (Get-Process -Name 'Dominions4' -ErrorAction SilentlyContinue) {
        throw 'Dominions 4 が起動中です。ゲームを終了してから、もう一度実行してください。'
    }

    $patchDir = $PSScriptRoot
    $exePatch  = Get-Content (Join-Path $patchDir 'exe_patch.json')  -Raw -Encoding UTF8 | ConvertFrom-Json
    $fontPatch = Get-Content (Join-Path $patchDir 'font_patch.json') -Raw -Encoding UTF8 | ConvertFrom-Json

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

    $exePath  = Join-Path $gameDir 'Dominions4.exe'
    $fontPath = Join-Path $gameDir 'data\smallfont.trs'
    if (-not (Test-Path $fontPath)) {
        throw "フォントファイルが見つかりません: $fontPath"
    }

    Write-Info 'バージョンを確認しています...'
    $exeState  = Get-TargetState $exePath  $exePatch
    $fontState = Get-TargetState $fontPath $fontPatch

    if ($exeState -eq 'unknown') {
        throw ('Dominions4.exe のバージョンが対応外です。' + "`n" +
               'このパッチは Steam 版 Dominions 4 v4.35 専用です。' + "`n" +
               'Steam のアップデート等で exe が書き換わっている場合は適用できません。')
    }
    if ($fontState -eq 'unknown') {
        throw ('smallfont.trs の内容が想定と異なります。' + "`n" +
               'このパッチは Steam 版 Dominions 4 v4.35 専用です。')
    }
    if ($exeState -eq 'final' -and $fontState -eq 'final') {
        Write-Warn '日本語化パッチは既に適用済みのようです。'
    }

    Write-Host ''
    Write-Info 'パッチを適用しています...'
    if ($exeState -eq 'base') {
        Invoke-PatchFile $exePath $exePatch 'Dominions4.exe'
    } else {
        Write-Info '  Dominions4.exe は適用済みのためスキップしました。'
    }
    if ($fontState -eq 'base') {
        Invoke-PatchFile $fontPath $fontPatch 'smallfont.trs (フォント)'
    } else {
        Write-Info '  smallfont.trs は適用済みのためスキップしました。'
    }

    Write-Host ''
    Write-Info '翻訳MODをコピーしています...'
    $modsSrc = Join-Path $patchDir 'mods'
    $modsDst = Join-Path $env:APPDATA 'Dominions4\mods'
    if (-not (Test-Path $modsDst)) {
        New-Item -ItemType Directory -Force -Path $modsDst | Out-Null
    }
    foreach ($f in $MOD_FILES) {
        Copy-Item (Join-Path $modsSrc $f) (Join-Path $modsDst $f) -Force
        Write-Info "  コピーしました: $f"
    }

    Write-Host ''
    Write-Host '============================================================'
    Write-Ok '  日本語化パッチの適用が完了しました！'
    Write-Host '============================================================'
    Write-Host ''
    Write-Host '次の手順:'
    Write-Host '  1. Dominions 4 を起動してください。'
    Write-Host '  2. メインメニューの「モッド」(Mods) 画面で、次の4つを有効化してください。'
    Write-Host '       - 日本語化：呪文'
    Write-Host '       - 日本語化：ユニット'
    Write-Host '       - 日本語化：アイテム'
    Write-Host '       - 日本語化：国家'
    Write-Host '  3. 新規ゲームを作成すると、日本語で遊べます。'
    Write-Host ''
    Write-Host 'メモ:'
    Write-Host '  - 元ファイルは Dominions4.exe.bak-jp / smallfont.trs.bak-jp として保存されています。'
    Write-Host '  - 元に戻す場合は「アンインストール.bat」を実行してください。'
    Write-Host '  - Steam の整合性チェックやアップデートで exe が元に戻った場合は、'
    Write-Host '    このインストーラをもう一度実行すれば再適用できます。'
    Write-Host ''
} catch {
    Write-Host ''
    Write-Err 'エラーが発生したため、中止しました。'
    Write-Err $_.Exception.Message
    Write-Host ''
    Write-Host 'ゲームファイルが書き換わっていないか、.bak-jp バックアップから'
    Write-Host '復旧できる状態になっています (アンインストール.bat でも復旧できます)。'
    Write-Host ''
}
