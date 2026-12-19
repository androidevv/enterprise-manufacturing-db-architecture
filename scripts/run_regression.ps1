
# Milestone 6 - Manufacturing Regression Runner
# Windows PowerShell 5.1
# Scope: manufacturing preflight and goods receipt posting regression.
# Test fixtures are rolled back; no deployment scripts are executed.
# Target: MFG_DEPLOY_TEST / FREEPDB1.

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "results\regression"

$connectIdentifier = "MFG_DEPLOY_TEST@//localhost:1521/FREEPDB1"

# Explicit allowlist: MFG_DEPLOY_TEST / FREEPDB1 only.
$scripts = @(
    "tests\regression\preflight_mfg.sql"
    "tests\regression\manufacturing\goods_receipt\test_goods_receipt_posting.sql"
)
$sqlplusPath = (Get-Command sqlplus.exe -ErrorAction Stop).Source

if (-not (Test-Path $logRoot)) {
    New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
}

$runStamp = Get-Date -Format "yyyyMMdd-HHmmss-fff"
$logFile = Join-Path $logRoot "regression-$runStamp.log"

Write-Host ""
Write-Host "=== M6 MANUFACTURING REGRESSION RUNNER ==="
Write-Host "Target: MFG_DEPLOY_TEST / FREEPDB1"
Write-Host "Scripts approved: $($scripts.Count)"
Write-Host "Log: $logFile"
Write-Host ""

Push-Location $repoRoot

$transcriptStarted = $false

try {
    Start-Transcript -Path $logFile -Force | Out-Null
    $transcriptStarted = $true

    foreach ($relativeScript in $scripts) {
        $fullPath = Join-Path $repoRoot $relativeScript

        if (-not (Test-Path $fullPath -PathType Leaf)) {
            throw "Approved SQL script not found: $relativeScript"
        }

        Write-Host ""
        Write-Host "Running: $relativeScript"
        Write-Host "Enter the MFG_DEPLOY_TEST password when prompted."

        # No pipeline: SQL*Plus retains interactive console input.
        & $sqlplusPath -L $connectIdentifier "@$fullPath"

        # Capture immediately, before another native command runs.
        $sqlExitCode = $LASTEXITCODE

        if ($sqlExitCode -ne 0) {
            throw "SQL*Plus failed: $relativeScript (exit code $sqlExitCode)"
        }

        Write-Host "PASS: $relativeScript"
    }

    Write-Host ""
    Write-Host "=== REGRESSION RUN PASSED ==="
}
catch {
    Write-Host ""
    Write-Host "=== REGRESSION RUN FAILED ===" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
finally {
    if ($transcriptStarted) {
        Stop-Transcript | Out-Null
    }

    Pop-Location
}

Write-Host "Log saved: $logFile"