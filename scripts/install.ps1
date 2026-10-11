param(
    [Parameter(Mandatory = $true)]
    [string]$Connection
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot

if (-not (Get-Command sqlplus -ErrorAction SilentlyContinue)) {
    throw "SQL*Plus was not found in PATH. Install Oracle SQL*Plus or add it to PATH."
}

Write-Host "Repository: $RepoRoot"
Write-Host "Installer:  database/install.sql"
Write-Host "Target:     $Connection"
Write-Host "Use only a fresh, dedicated, empty schema."

& sqlplus -L $Connection "@database/install.sql"
$SqlPlusExitCode = $LASTEXITCODE

if ($SqlPlusExitCode -ne 0) {
    Write-Error "Installation failed. SQL*Plus exit code: $SqlPlusExitCode"
    exit $SqlPlusExitCode
}

Write-Host "SQL*Plus returned success."
