#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Version,
    [string]$Archive
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Set-ApiKeys {
    param([string]$Root)
    $secretsDir = Join-Path $Root 'secrets'
    New-Item -ItemType Directory -Force -Path $secretsDir | Out-Null
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    foreach ($provider in 'tencent','alibaba','openrouter','openai') {
        $keyFile = Join-Path $secretsDir "$provider.key"
        $current = ''
        if (Test-Path $keyFile) { $current = (Get-Content -Raw $keyFile).Trim() }
        if ($current -and $current -notlike 'YOUR_*') {
            Write-Host "$provider key already configured."
            continue
        }
        $prompt = "Paste your $provider API key (input hidden). Press Enter to skip if you don't use this provider"
        $val = ''
        try {
            if ([Console]::IsInputRedirected) {
                $val = (Read-Host $prompt)
            } else {
                $sec = Read-Host $prompt -AsSecureString
                $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
                try { $val = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
                finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
            }
        } catch { $val = '' }
        $val = $val.Trim()
        if ($val) {
            [IO.File]::WriteAllText($keyFile, $val + "`n", $utf8NoBom)
            Write-Host "Saved $provider key to secrets\$provider.key"
        } else {
            Write-Warning "Skipped $provider - edit secrets\$provider.key before launching."
        }
    }
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $Version) { $Version = (Get-Content -Raw (Join-Path $root 'VERSION')).Trim() }
switch ($env:PROCESSOR_ARCHITECTURE) {
    'AMD64' { $target = 'x86_64-pc-windows-msvc'; $plat = 'win-x64' }
    'ARM64' { $target = 'aarch64-pc-windows-msvc'; $plat = 'win-arm64' }
    default { throw "Unsupported architecture: $env:PROCESSOR_ARCHITECTURE" }
}
$asset = "codex-package-$target.tar.gz"
$dest = Join-Path $root "bin\$plat"
if (Test-Path (Join-Path $dest 'codex.exe')) {
    Write-Host "Codex already installed at $dest (delete it to reinstall)."
    Set-ApiKeys -Root $root
    exit 0
}
$work = Join-Path $env:TEMP ("codex-setup-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $work | Out-Null
try {
    if ($Archive) {
        $archivePath = (Resolve-Path -LiteralPath $Archive).Path
    } else {
        $archivePath = Join-Path $work $asset
        Write-Host "Downloading $asset (rust-v$Version)..."
        Invoke-WebRequest -Uri "https://github.com/openai/codex/releases/download/rust-v$Version/$asset" -OutFile $archivePath -UseBasicParsing
    }
    $sumsPath = Join-Path $work 'SHA256SUMS'
    try {
        Invoke-WebRequest -Uri "https://github.com/openai/codex/releases/download/rust-v$Version/codex-package_SHA256SUMS" -OutFile $sumsPath -UseBasicParsing
    } catch {
        if (-not $Archive) { throw }
        Write-Warning 'Could not fetch SHA256SUMS; skipping checksum verification.'
    }
    if (Test-Path $sumsPath) {
        $line = Select-String -Path $sumsPath -Pattern ([regex]::Escape($asset)) | Select-Object -First 1
        if (-not $line) { throw "No checksum for $asset in SHA256SUMS." }
        $expected = ($line.Line -split '\s+')[0].ToLower()
        $actual = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLower()
        if ($actual -ne $expected) { throw "SHA256 mismatch for $asset." }
        Write-Host 'SHA256 verified.'
    }
    $stage = Join-Path $work 'stage'
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    tar -xzf $archivePath -C $stage
    if ($LASTEXITCODE -ne 0) { throw 'tar extraction failed.' }
    $innerBin = Join-Path $stage 'bin'
    if (Test-Path $innerBin) {
        Get-ChildItem -LiteralPath $innerBin | Move-Item -Destination $stage
        Remove-Item -LiteralPath $innerBin -Force
    }
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    Get-ChildItem -LiteralPath $stage | Copy-Item -Destination $dest -Recurse -Force
    Write-Host "Installed Codex $Version to $dest"
    Set-ApiKeys -Root $root
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
