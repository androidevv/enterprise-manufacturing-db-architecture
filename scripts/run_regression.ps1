
# Milestone 6.3 - Hardened Manufacturing Regression Runner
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

$requiredMarkers = @(
    "=== M6 PREFLIGHT PASSED ==="
    "M6 GOODS RECEIPT POSTING REGRESSION PASSED."
    "PROCUREMENT CHECKS PASSED: 10"
    "INVENTORY LEDGER CHECKS PASSED: 15"
    "=== REGRESSION RUN PASSED ==="
)

$requiredRollbackMarkers = @(
    "ROLLBACK PASSED: All test fixture DML was undone."
    "All test fixture DML rolled back successfully."
    "All test DML rolled back successfully."
)

$sqlplusPath = (Get-Command sqlplus.exe -ErrorAction Stop).Source

if (-not (Test-Path -LiteralPath $logRoot -PathType Container)) {
    New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
}

$runStamp = Get-Date -Format "yyyyMMdd-HHmmss-fff"
$logFile = Join-Path $logRoot "regression-$runStamp.log"
$driverFile = Join-Path $env:TEMP "m63-regression-$runStamp.sql"

$runFailed = $false

Write-Host ""
Write-Host "=== M6.3 MANUFACTURING REGRESSION RUNNER ==="
Write-Host "Target: MFG_DEPLOY_TEST / FREEPDB1"
Write-Host "Scripts approved: $($scripts.Count)"
Write-Host "Log: $logFile"
Write-Host "One SQL*Plus login will be used."
Write-Host ""

Push-Location $repoRoot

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
    $escapedLogPath = $logFile.Replace('\', '/').Replace('"', '""')

    $driverLines = @(
        "WHENEVER OSERROR EXIT FAILURE"
        "WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK"
        "SET ECHO ON"
        "SET SERVEROUTPUT ON"
        "SET VERIFY OFF"
        "SET FEEDBACK ON"
        "SPOOL `"$escapedLogPath`""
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
    $driverLines += "SPOOL OFF"
    $driverLines += "EXIT SUCCESS"

    Set-Content -LiteralPath $driverFile -Value $driverLines -Encoding ASCII

    Write-Host "Starting SQL*Plus. Enter the MFG_DEPLOY_TEST password once."
    Write-Host "SQL*Plus output will be spooled to: $logFile"

    & $sqlplusPath -L $connectIdentifier "@$driverFile"
    $sqlExitCode = $LASTEXITCODE

    if ($sqlExitCode -ne 0) {
        throw "SQL*Plus regression suite failed (exit code $sqlExitCode)."
    }

    if (-not (Test-Path -LiteralPath $logFile -PathType Leaf)) {
        throw "SQL*Plus regression log was not created."
    }

    $logContent = Get-Content -LiteralPath $logFile -Raw

    if ([string]::IsNullOrWhiteSpace($logContent)) {
        throw "SQL*Plus regression log is empty."
    }

    # SQL*Plus command errors may not trigger WHENEVER SQLERROR.
    if ($logContent -match '(?im)^\s*SP2-\d{4}:') {
        throw "SQL*Plus SP2 command error detected. Inspect the regression log."
    }

    # Verify every test reported its expected success marker.
    foreach ($marker in $requiredMarkers) {
        $pattern = "(?m)^" + [regex]::Escape($marker) + "\s*$"

        if ($logContent -notmatch $pattern) {
            throw "Required success marker missing: $marker"
        }
    }

    # Verify every DML test reported its rollback confirmation.
    foreach ($marker in $requiredRollbackMarkers) {
        $pattern = "(?m)^" + [regex]::Escape($marker) + "\s*$"

        if ($logContent -notmatch $pattern) {
            throw "Required rollback confirmation missing: $marker"
        }
    }

    Write-Host ""
    Write-Host "All SQL*Plus and regression checks passed."
    Write-Host "All required success markers found."
    Write-Host "All required rollback confirmations found."
}
catch {
    $runFailed = $true

    Write-Host ""
    Write-Host "=== REGRESSION RUN FAILED ===" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
}
finally {
    if (Test-Path -LiteralPath $driverFile) {
        Remove-Item -LiteralPath $driverFile -Force
    }

    Pop-Location
}

if ($runFailed) {
    Write-Host "Inspect log: $logFile" -ForegroundColor Yellow
    exit 1
}

Write-Host ""
Write-Host "=== M6.3 REGRESSION RUN PASSED ===" -ForegroundColor Green
Write-Host "Log saved: $logFile"
