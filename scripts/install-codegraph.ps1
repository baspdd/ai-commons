<#
.SYNOPSIS
    Install the codegraph CLI and register its MCP server for Claude Code (user level).

.DESCRIPTION
    Machine setup, not project setup: run once per machine and every project and every
    Claude Code session on it gets the codegraph MCP server declared in manifests/mcp.json.
    Safe to run again.

      1. Installs @colbymchenry/codegraph (pinned) with npm -g. Node.js must be installed.
      2. Registers `codegraph serve --mcp` as a user-scope MCP server in Claude Code.
      3. Adds .codegraph/ to the user's global git ignore file.

    Each project still needs its own index: run `codegraph init` in the project root.
    The tool names in manifests/mcp.json match the pinned version; check them before
    raising -Version. Remove with: claude mcp remove codegraph -s user;
    npm uninstall -g @colbymchenry/codegraph

.PARAMETER Version
    @colbymchenry/codegraph version to install.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/install-codegraph.ps1
#>
[CmdletBinding()]
param(
    [string]$Version = '0.9.8'
)

$ErrorActionPreference = 'Stop'
$Package = '@colbymchenry/codegraph'

function Write-Step([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }

# Windows PowerShell 5.1 turns a native command's stderr into terminating errors under
# ErrorActionPreference=Stop, so native calls run with Continue and are judged by their
# exit code only.
function Invoke-Native([string]$Exe, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    & $Exe @Arguments 2>&1 | ForEach-Object { "$_" } | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$Exe $($Arguments -join ' ') failed with exit code $LASTEXITCODE" }
}

function Get-NativeOutput([string]$Exe, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    $out = & $Exe @Arguments 2>$null | ForEach-Object { "$_" }
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = @($out) }
}

# 1. codegraph CLI
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    throw 'npm is not on PATH. Install Node.js (LTS) first: https://nodejs.org/'
}
$current = $null
if (Get-Command codegraph -ErrorAction SilentlyContinue) {
    $current = (Get-NativeOutput codegraph @('--version')).Output | Where-Object { $_ -match '^\d+\.\d+' } | Select-Object -First 1
}
if ($current -eq $Version) {
    Write-Step "codegraph $Version is already installed"
} else {
    Write-Step "Installing $Package@$Version (found: $(if ($current) { $current } else { 'none' }))"
    Invoke-Native npm @('install', '-g', "$Package@$Version")
    $npmBin = (Get-NativeOutput npm @('prefix', '-g')).Output | Select-Object -First 1
    if ($npmBin -and -not (($env:Path -split ';') -contains $npmBin)) { $env:Path = "$npmBin;$env:Path" }
}

# 2. Register the MCP server with Claude Code (user scope), as declared in manifests/mcp.json
if (Get-Command claude -ErrorAction SilentlyContinue) {
    if ((Get-NativeOutput claude @('mcp', 'get', 'codegraph')).ExitCode -eq 0) {
        Write-Step 'Claude Code already has the codegraph MCP server'
    } else {
        Write-Step 'Registering codegraph MCP server with Claude Code (user scope)'
        Invoke-Native claude @('mcp', 'add', '--scope', 'user', 'codegraph', '--', 'codegraph', 'serve', '--mcp')
    }
} else {
    Write-Warning 'The claude CLI is not on PATH; register the server by hand once it is:'
    Write-Host '    claude mcp add --scope user codegraph -- codegraph serve --mcp'
}

# 3. Keep .codegraph/ out of every repository
$ignoreFile = (Get-NativeOutput git @('config', '--global', 'core.excludesFile')).Output | Select-Object -First 1
if ($ignoreFile) {
    $ignoreFile = $ignoreFile -replace '^~', $env:USERPROFILE
} else {
    $configHome = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $env:USERPROFILE '.config' }
    $ignoreFile = Join-Path $configHome 'git\ignore'
}
$ignoreDir = Split-Path $ignoreFile -Parent
if (-not (Test-Path $ignoreDir)) { New-Item -ItemType Directory -Path $ignoreDir | Out-Null }
$lines = if (Test-Path $ignoreFile) { @(Get-Content $ignoreFile) } else { @() }
if ($lines -notcontains '.codegraph/') {
    $prefix = ''
    if ((Test-Path $ignoreFile) -and (Get-Item $ignoreFile).Length -gt 0) {
        $raw = [IO.File]::ReadAllText($ignoreFile)
        if (-not $raw.EndsWith("`n")) { $prefix = "`n" }
    }
    [IO.File]::AppendAllText($ignoreFile, "$prefix# codegraph index (ai-commons install-codegraph)`n.codegraph/`n")
    Write-Step "Added .codegraph/ to $ignoreFile"
} else {
    Write-Step ".codegraph/ is already in $ignoreFile"
}

Write-Step "Done: codegraph $((Get-NativeOutput codegraph @('--version')).Output | Where-Object { $_ -match '^\d+\.\d+' } | Select-Object -First 1)"
Write-Host 'Restart Claude Code, then run `codegraph init` in each project root to build its index.'
