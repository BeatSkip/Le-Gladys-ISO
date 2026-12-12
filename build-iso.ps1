<#
.SYNOPSIS
    Builds a bootable Ubuntu 24.04 LTS ISO with Le-Gladys automatically installed.
.DESCRIPTION
    Runs the ISO builder inside an official ubuntu:24.04 Docker container so you do
    not need xorriso or Linux tools installed on Windows. Caches the upstream Ubuntu
    ISO under .\cache\ so rebuilds finish in ~15 seconds.
.EXAMPLE
    .\build-iso.ps1
    .\build-iso.ps1 -ConfigFile .\config.env
    .\build-iso.ps1 -ValidateOnly
#>
[CmdletBinding()]
param(
    [string]$ConfigFile = "",
    [switch]$ValidateOnly
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker is required on Windows to build the ISO. Install Docker Desktop (or run ./scripts/build-iso.sh inside WSL2)."
}

$ConfigArg = "/work/config.env.example"
if ($ConfigFile -ne "") {
    if (-not (Test-Path $ConfigFile)) {
        throw "Config file not found: $ConfigFile"
    }
    $Resolved = (Resolve-Path $ConfigFile).Path
    if (-not $Resolved.StartsWith($RepoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "ConfigFile must be inside $RepoRoot"
    }
    $Rel = $Resolved.Substring($RepoRoot.Length).TrimStart('\', '/').Replace('\', '/')
    $ConfigArg = "/work/$Rel"
} elseif (Test-Path (Join-Path $RepoRoot "config.env")) {
    $ConfigArg = "/work/config.env"
}

$ContainerCmd = if ($ValidateOnly) {
    @"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq openssl python3 python3-yaml >/dev/null
bash /work/scripts/render-autoinstall.sh "$ConfigArg" /work/build/stage
bash /work/scripts/validate.sh /work/build/stage
"@
} else {
    @"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq ca-certificates curl xorriso openssl python3 python3-yaml >/dev/null
bash /work/scripts/build-iso.sh "$ConfigArg"
"@
}

Write-Host "[le-gladys-iso] Running builder in ubuntu:24.04 Docker container..." -ForegroundColor Cyan
docker run --rm `
    -v "${RepoRoot}:/work" `
    -w /work `
    ubuntu:24.04 `
    bash -c ($ContainerCmd -replace "`r`n", "`n")

if ($LASTEXITCODE -ne 0) {
    throw "ISO build failed with exit code $LASTEXITCODE"
}
