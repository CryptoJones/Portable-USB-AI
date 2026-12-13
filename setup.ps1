#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Version,
    [string]$Archive
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Repairs home\ so `codex --profile tencent` uses Tencent TokenHub.
# Never runs `codex login`. That stores an OpenAI credential and leaves
# people who do not use OpenAI stuck.

function Read-Utf8([string]$Path) {
    return ([IO.File]::ReadAllText($Path) -replace "`r`n", "`n" -replace "`r", "`n")
}

function Write-Utf8([string]$Path, [string]$Text) {
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    if (-not $Text.EndsWith("`n")) { $Text += "`n" }
    [IO.File]::WriteAllText($Path, $Text, $utf8)
}

function Remove-Utf8Bom([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $rest = New-Object byte[] ($bytes.Length - 3)
        [Array]::Copy($bytes, 3, $rest, 0, $rest.Length)
        [IO.File]::WriteAllBytes($Path, $rest)
        Write-Host "Stripped UTF-8 BOM from $Path"
    }
}

function Add-RequiresOpenAiAuth([string]$Text) {
    $lines = $Text -split "`n"
    $out = New-Object System.Collections.Generic.List[string]
    $inside = $false
    $saw = $false
    foreach ($line in $lines) {
        if ($line -match '^\[model_providers\.') {
            if ($inside -and -not $saw) { $out.Add('requires_openai_auth = false') }
            $inside = $true
            $saw = $false
            $out.Add($line)
            continue
        }
        if ($inside -and $line -match '^\[') {
            if (-not $saw) { $out.Add('requires_openai_auth = false') }
            $inside = $false
        }
        if ($inside -and $line -eq 'requires_openai_auth = false') { $saw = $true }
        if ($inside -and $line -eq '' -and -not $saw) {
            $out.Add('requires_openai_auth = false')
            $saw = $true
        }
        $out.Add($line)
    }
    if ($inside -and -not $saw) { $out.Add('requires_openai_auth = false') }
    return ($out -join "`n")
}

function Repair-ConfigToml([string]$CodexHome) {
    $path = Join-Path $CodexHome 'config.toml'
    if (-not (Test-Path -LiteralPath $path)) { throw 'setup: missing home\config.toml' }
    $text = Read-Utf8 $path
    $orig = $text
    $text = [regex]::Replace($text, '(?m)^\[model_providers\.openai\]$', '[model_providers.openai-api]')
    $text = $text.Replace('https://tokenhub-intl.tencentcloudmaas.com/plan/openai/v1', 'https://tokenhub-intl.tencentcloudmaas.com/plan/v3')
    $text = Add-RequiresOpenAiAuth $text
    if ($text -notmatch '(?m)^\[model_providers\.tencent\]$') {
        $text = $text.TrimEnd() + @"

[model_providers.tencent]
name = "Tencent TokenHub Token Plan"
base_url = "https://tokenhub-intl.tencentcloudmaas.com/plan/v3"
env_key = "TENCENT_API_KEY"
wire_api = "responses"
requires_openai_auth = false
stream_idle_timeout_ms = 300000
"@
    }
    if ($text -ne $orig) {
        Write-Utf8 $path $text
        Write-Host 'Updated home\config.toml. Custom providers do not require an OpenAI login.'
    }
}

function Repair-OpenAiProfile([string]$CodexHome) {
    $path = Join-Path $CodexHome 'openai.config.toml'
    if (-not (Test-Path -LiteralPath $path)) { return }
    $text = Read-Utf8 $path
    $updated = [regex]::Replace($text, '(?m)^model_provider = "openai"$', 'model_provider = "openai-api"')
    if ($updated -ne $text) {
        Write-Utf8 $path $updated
        Write-Host 'Pointed the openai profile at openai-api. The id openai is reserved and blocks every profile.'
    }
}

function Repair-TencentProfile([string]$CodexHome) {
    $path = Join-Path $CodexHome 'tencent.config.toml'
    $canonical = @"
model = "hy4"
model_provider = "tencent"
model_reasoning_effort = "high"

[tui]
screen_reader_detection_done = true
"@
    if (-not (Test-Path -LiteralPath $path)) {
        Write-Utf8 $path $canonical
        Write-Host 'Wrote home\tencent.config.toml for --profile tencent.'
        return
    }
    $text = Read-Utf8 $path
    $lines = $text -split "`n"
    $out = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($line in $lines) {
        if ($line -match '^\[model_provider_config\.openapi\]') { $skip = $true; continue }
        if ($skip -and $line -match '^\[') { $skip = $false }
        if ($skip) { continue }
        $out.Add($line.Replace('https://tokenhub-intl.tencentcloudmaas.com/plan/openai/v1', 'https://tokenhub-intl.tencentcloudmaas.com/plan/v3'))
    }
    $updated = ($out -join "`n")
    if ($updated -notmatch '(?m)^model_provider = "tencent"$') { $updated = $canonical }
    if ($updated -ne $text) {
        Write-Utf8 $path $updated
        Write-Host 'Rewrote home\tencent.config.toml. --profile tencent uses Tencent TokenHub, not OpenAI.'
    }
}

function Test-Provider([string]$Text, [string]$Id, [string]$Url, [string]$EnvName) {
    $inside = $false
    $sawUrl = $false; $sawEnv = $false; $sawWire = $false; $sawAuth = $false
    foreach ($line in ($Text -split "`n")) {
        if ($line -eq "[model_providers.$Id]") { $inside = $true; continue }
        if ($inside -and $line.StartsWith('[')) { $inside = $false }
        if (-not $inside) { continue }
        if ($line.Contains($Url)) { $sawUrl = $true }
        if ($line -eq "env_key = `"$EnvName`"") { $sawEnv = $true }
        if ($line -eq 'wire_api = "responses"') { $sawWire = $true }
        if ($line -eq 'requires_openai_auth = false') { $sawAuth = $true }
    }
    return ($sawUrl -and $sawEnv -and $sawWire -and $sawAuth)
}

function Assert-Profile([string]$CodexHome, [string]$File, [string]$Provider) {
    $path = Join-Path $CodexHome $File
    $text = Read-Utf8 $path
    if ($text -notmatch "(?m)^model_provider = `"$Provider`"$") {
        throw "setup: home\$File must set model_provider = `"$Provider`"."
    }
}

function Ensure-CodexHome([string]$Root) {
    $codexHome = Join-Path $Root 'home'
    Get-ChildItem -LiteralPath $codexHome -Recurse -File |
        Where-Object { $_.Extension -eq '.toml' -or $_.Extension -eq '.json' } |
        ForEach-Object { Remove-Utf8Bom $_.FullName }
    Repair-ConfigToml $codexHome
    Repair-OpenAiProfile $codexHome
    Repair-TencentProfile $codexHome
    $config = Read-Utf8 (Join-Path $codexHome 'config.toml')
    if (-not (Test-Provider $config 'tencent' 'https://tokenhub-intl.tencentcloudmaas.com/plan/v3' 'TENCENT_API_KEY')) {
        throw 'setup: home\config.toml Tencent provider is incomplete.'
    }
    if (-not (Test-Provider $config 'alibaba' 'https://token-plan.ap-southeast-1.maas.aliyuncs.com/compatible-mode/v1' 'ALIBABA_API_KEY')) {
        throw 'setup: home\config.toml Alibaba provider is incomplete.'
    }
    if (-not (Test-Provider $config 'openrouter' 'https://openrouter.ai/api/v1' 'OPENROUTER_API_KEY')) {
        throw 'setup: home\config.toml OpenRouter provider is incomplete.'
    }
    if (-not (Test-Provider $config 'openai-api' 'https://api.openai.com/v1' 'OPENAI_API_KEY')) {
        throw 'setup: home\config.toml OpenAI provider is incomplete.'
    }
    Assert-Profile $codexHome 'tencent.config.toml' 'tencent'
    Assert-Profile $codexHome 'alibaba.config.toml' 'alibaba'
    Assert-Profile $codexHome 'openrouter.config.toml' 'openrouter'
    Assert-Profile $codexHome 'openai.config.toml' 'openai-api'
    Get-ChildItem -LiteralPath $codexHome -Filter *.model_catalog.json -File | ForEach-Object {
        $catalog = Read-Utf8 $_.FullName
        if ($catalog -notlike '*"supported_reasoning_levels"*') {
            throw "setup: $($_.Name) is missing supported_reasoning_levels. Codex will not start."
        }
    }
}

function Set-ApiKeys {
    param([string]$Root)
    $secretsDir = Join-Path $Root 'secrets'
    New-Item -ItemType Directory -Force -Path $secretsDir | Out-Null
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    foreach ($provider in 'tencent','alibaba','openrouter','openai') {
        $keyFile = Join-Path $secretsDir "$provider.key"
        $current = ''
        if (Test-Path -LiteralPath $keyFile) { $current = (Get-Content -Raw -LiteralPath $keyFile).Trim() }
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
        $val = "$val".Trim()
        if ($val) {
            [IO.File]::WriteAllText($keyFile, $val + "`n", $utf8NoBom)
            Write-Host "Saved $provider key to secrets\$provider.key"
        } else {
            if (-not (Test-Path -LiteralPath $keyFile) -or -not (Get-Item -LiteralPath $keyFile).Length) {
                $placeholder = 'YOUR_' + $provider.ToUpperInvariant() + "_API_KEY`n"
                [IO.File]::WriteAllText($keyFile, $placeholder, $utf8NoBom)
            }
            Write-Host "Skipped $provider. The other profiles still launch, and none of them sign in to OpenAI unless you chose the openai profile."
        }
    }
}

function Show-NextStep {
    Write-Host 'Tencent does not use an OpenAI account. Start it with:'
    Write-Host '  launch.bat --profile tencent'
    Write-Host 'Other profiles: alibaba, openrouter, openai'
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Ensure-CodexHome -Root $root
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
    Show-NextStep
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
    Show-NextStep
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
