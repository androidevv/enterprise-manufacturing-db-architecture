
# Milestone 6 - Manufacturing Regression Runner
# Windows PowerShell 5.1
# One SQL*Plus session; one interactive password prompt.
# Target: MFG_DEPLOY_TEST / FREEPDB1.

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$logRoot = Join-Path $repoRoot "results\regression"
$connectIdentifier = "MFG_DEPLOY_TEST@//localhost:1521/FREEPDB1"

$scripts = @(
    "tests\regression\preflight_mfg.sql"
    "tests\regression\manufacturing\goods_receipt\test_goods_receipt_posting.sql"
    "tests\regression\manufacturing\procurement\test_purchase_order_constraints.sql"
    "tests\regression\manufacturing\inventory\test_inventory_ledger_integrity.sql"
)

$sqlplusPath = (Get-Command sqlplus.exe -ErrorAction Stop).Source

if (-not (Test-Path -LiteralPath $logRoot -PathType Container)) {
    New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
}

$runStamp = Get-Date -Format "yyyyMMdd-HHmmss-fff"
$logFile = Join-Path $logRoot "regression-$runStamp.log"
$driverFile = Join-Path $env:TEMP "m6-regression-$runStamp.sql"

Write-Host ""
Write-Host "=== M6 MANUFACTURING REGRESSION RUNNER ==="
Write-Host "Target: MFG_DEPLOY_TEST / FREEPDB1"
Write-Host "Scripts approved: $($scripts.Count)"
Write-Host "Log: $logFile"
Write-Host "One SQL*Plus login will be used."
Write-Host ""

Push-Location $repoRoot
$transcriptStarted = $false

try {
    # Validate all approved scripts before connecting.
    foreach ($relativeScript in $scripts) {
        $fullPath = Join-Path $repoRoot $relativeScript

        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            throw "Approved SQL script not found: $relativeScript"
        }
    }

    # Build temporary SQL*Plus driver.
    # No credentials are written to this file.
    $driverLines = @(
        "WHENEVER OSERROR EXIT FAILURE"
        "WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK"
        "SET ECHO ON"
        "SET SERVEROUTPUT ON"
        "SET VERIFY OFF"
    )

    foreach ($relativeScript in $scripts) {
        $fullPath = Join-Path $repoRoot $relativeScript
        $escapedPath = $fullPath.Replace('\', '/').Replace('"', '""')

        $driverLines += ""
        $driverLines += "PROMPT ============================================================"
        $driverLines += "PROMPT RUNNING: $relativeScript"
        $driverLines += "PROMPT ============================================================"
        $driverLines += "@`"$escapedPath`""
        $driverLines += "PROMPT COMPLETED: $relativeScript"
    }

    $driverLines += ""
    $driverLines += "PROMPT === REGRESSION RUN PASSED ==="
    $driverLines += "EXIT SUCCESS"

    Set-Content -LiteralPath $driverFile -Value $driverLines -Encoding ASCII

    Start-Transcript -Path $logFile -Force | Out-Null
    $transcriptStarted = $true

    Write-Host "Starting SQL*Plus. Enter the MFG_DEPLOY_TEST password once."

    & $sqlplusPath -L $connectIdentifier "@$driverFile"
    $sqlExitCode = $LASTEXITCODE

    if ($sqlExitCode -ne 0) {
        throw "SQL*Plus regression suite failed (exit code $sqlExitCode)."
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

    if (Test-Path -LiteralPath $driverFile) {
        Remove-Item -LiteralPath $driverFile -Force
    }

    Pop-Location
}

Write-Host "Log saved: $logFile"