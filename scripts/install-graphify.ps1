<#
.SYNOPSIS
    Install the graphify CLI and register its /graphify skill for Claude Code (user level).

.DESCRIPTION
    Machine setup, not project setup: run once per machine and every project and every
    Claude Code session on it can use /graphify. Safe to run again.

      1. Installs uv with winget when it is missing.
      2. Installs graphifyy (pinned) as a uv tool on its own Python, so the system Python
         version does not matter.
      3. Backs up ~/.claude/settings.json and ~/.claude/CLAUDE.md, then runs
         `graphify install` (skill in ~/.claude/skills/graphify, registration in CLAUDE.md).
      4. Adds graphify-out/ to the user's global git ignore file.

    Graphify parses code locally (tree-sitter); no account is needed and code does not
    leave the machine. Remove with: graphify uninstall; uv tool uninstall graphifyy

.PARAMETER Version
    graphifyy version to install.

.PARAMETER Python
    Python version uv uses for the graphify tool environment (graphify supports 3.11.5-3.14).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/install-graphify.ps1
#>
[CmdletBinding()]
param(
    [string]$Version = '0.9.129',
    [string]$Python = '3.13'
)

$ErrorActionPreference = 'Stop'

# Trust the OS certificate store: behind a TLS-inspecting corporate proxy uv's bundled
# Mozilla roots fail with "invalid peer certificate: UnknownIssuer".
if (-not $env:UV_SYSTEM_CERTS) { $env:UV_SYSTEM_CERTS = 'true' }

function Write-Step([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }

# Windows PowerShell 5.1 turns a native command's stderr into terminating errors under
# ErrorActionPreference=Stop (uv and winget report progress on stderr), so native calls run
# with Continue and are judged by their exit code only.
function Invoke-Native([string]$Exe, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    & $Exe @Arguments 2>&1 | ForEach-Object { "$_" } | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$Exe $($Arguments -join ' ') failed with exit code $LASTEXITCODE" }
}

function Get-NativeOutput([string]$Exe, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    & $Exe @Arguments 2>$null | ForEach-Object { "$_" }
}

function Add-PathEntry([string]$Dir) {
    if ($Dir -and (Test-Path $Dir) -and -not (($env:Path -split ';') -contains $Dir)) {
        $env:Path = "$Dir;$env:Path"
    }
}

function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user, $env:Path) | Where-Object { $_ }) -join ';'
    Add-PathEntry (Join-Path $env:USERPROFILE '.local\bin')
    Add-PathEntry (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links')
}

# 1. uv
Update-SessionPath
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    Write-Step 'Installing uv (winget astral-sh.uv)'
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'uv is missing and winget is not available. Install uv first: https://docs.astral.sh/uv/getting-started/installation/'
    }
    Invoke-Native winget @('install', '--id', 'astral-sh.uv', '-e', '--accept-source-agreements', '--accept-package-agreements')
    Update-SessionPath
    if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
        throw 'uv was installed but is not on PATH yet. Open a new terminal and run this script again.'
    }
}
Write-Step "uv: $(Get-NativeOutput uv @('--version'))"

# 2. graphify CLI
$wanted = "graphifyy v$Version"
$installed = @(Get-NativeOutput uv @('tool', 'list')) -match '^graphifyy v'
if ($installed -contains $wanted) {
    Write-Step "$wanted is already installed"
} else {
    Write-Step "Installing graphifyy==$Version on Python $Python"
    Invoke-Native uv @('tool', 'install', '--force', '--python', $Python, "graphifyy==$Version")
}
Invoke-Native uv @('tool', 'update-shell')
Add-PathEntry (Get-NativeOutput uv @('tool', 'dir', '--bin') | Select-Object -First 1)
if (-not (Get-Command graphify -ErrorAction SilentlyContinue)) {
    throw 'graphify is not on PATH. Open a new terminal and run this script again.'
}

# 3. Register the skill with Claude Code (user level)
# `graphify install` writes the skill under ~/.claude/skills/graphify and appends a short
# "# graphify" registration block to ~/.claude/CLAUDE.md; back up the files it may touch.
$claudeDir = Join-Path $env:USERPROFILE '.claude'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
foreach ($name in 'settings.json', 'CLAUDE.md') {
    $file = Join-Path $claudeDir $name
    if (Test-Path $file) {
        Copy-Item $file "$file.bak-$stamp"
        Write-Step "Backed up $name to $file.bak-$stamp"
    }
}
Write-Step 'Registering graphify with Claude Code (graphify install)'
Invoke-Native graphify @('install')

# 4. Keep graphify-out/ out of every repository
$ignoreFile = Get-NativeOutput git @('config', '--global', 'core.excludesFile') | Select-Object -First 1
if ($ignoreFile) {
    $ignoreFile = $ignoreFile -replace '^~', $env:USERPROFILE
} else {
    $configHome = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $env:USERPROFILE '.config' }
    $ignoreFile = Join-Path $configHome 'git\ignore'
}
$ignoreDir = Split-Path $ignoreFile -Parent
if (-not (Test-Path $ignoreDir)) { New-Item -ItemType Directory -Path $ignoreDir | Out-Null }
$lines = if (Test-Path $ignoreFile) { @(Get-Content $ignoreFile) } else { @() }
if ($lines -notcontains 'graphify-out/') {
    $prefix = ''
    if ((Test-Path $ignoreFile) -and (Get-Item $ignoreFile).Length -gt 0) {
        $raw = [IO.File]::ReadAllText($ignoreFile)
        if (-not $raw.EndsWith("`n")) { $prefix = "`n" }
    }
    [IO.File]::AppendAllText($ignoreFile, "$prefix# graphify output (ai-commons install-graphify)`ngraphify-out/`n")
    Write-Step "Added graphify-out/ to $ignoreFile"
} else {
    Write-Step "graphify-out/ is already in $ignoreFile"
}

Write-Step "Done: $(Get-NativeOutput graphify @('--version'))"
Write-Host 'Reload Claude Code, then run /graphify . in a project to build its graph.'
