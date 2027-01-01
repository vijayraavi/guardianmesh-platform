#Requires -Version 7.0
<#
.SYNOPSIS
  SafeRoute Circuit Breaker Fault Drill (AB#962) for Windows / PowerShell 7+.
.DESCRIPTION
  Starts Sustainability and SafeRoute locally, verifies live air-quality enrichment,
  stops Sustainability to trip the circuit breaker CLOSED -> OPEN, confirms cached and
  cold-cache degraded fallback while /readyz remains 200 (degraded=true), then restarts
  Sustainability to verify HALF-OPEN -> CLOSED recovery. Cost impact: Rs 0.
#>
[CmdletBinding()]
param(
    [int]$SustPort = 18001,
    [int]$SafeRoutePort = 18081,
    [string]$OpenTimeout = "3s"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$TmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("gm-cb-drill-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TmpDir | Out-Null

$SustProc = $null
$SrProc = $null
$SrErrLog = Join-Path $TmpDir "saferoute.log"
$SrBin = Join-Path $TmpDir ($(if ($IsWindows) { "saferoute.exe" } else { "saferoute" }))

function Invoke-SustainabilityStop {
    if ($script:SustProc -and -not $script:SustProc.HasExited) {
        Stop-Process -Id $script:SustProc.Id -Force -ErrorAction SilentlyContinue
        $script:SustProc.WaitForExit(3000) | Out-Null
    }
    $script:SustProc = $null
}

function Invoke-SustainabilityStart {
    $venvPy = Join-Path $RepoRoot "services/sustainability/.venv/Scripts/python.exe"
    if (-not (Test-Path $venvPy)) { $venvPy = Join-Path $RepoRoot "services/sustainability/.venv/bin/python" }
    if (-not (Test-Path $venvPy)) { $venvPy = Join-Path $RepoRoot "services/foundry-orchestrator/.venv/bin/python" }
    $py = if (Test-Path $venvPy) { $venvPy } else { "python" }
    $script:SustProc = Start-Process -FilePath $py `
        -ArgumentList "-m", "uvicorn", "app.main:app", "--host", "127.0.0.1", "--port", "$SustPort", "--log-level", "warning" `
        -WorkingDirectory (Join-Path $RepoRoot "services/sustainability") `
        -PassThru -NoNewWindow
    for ($i = 0; $i -lt 40; $i++) {
        try {
            Invoke-RestMethod -Uri "http://127.0.0.1:$SustPort/readyz" -TimeoutSec 1 | Out-Null
            return
        } catch { Start-Sleep -Milliseconds 250 }
    }
    throw "Sustainability did not become ready on :$SustPort"
}

try {
    Write-Output "=== GuardianMesh SafeRoute Circuit Breaker Drill (PowerShell) ==="
    Push-Location (Join-Path $RepoRoot "services/saferoute")
    go build -o $SrBin ./cmd/saferoute
    Pop-Location

    Write-Output "Starting Sustainability on :$SustPort..."
    Invoke-SustainabilityStart

    Write-Output "Starting SafeRoute on :$SafeRoutePort (CB_FAILURE_THRESHOLD=3, CB_SUCCESS_THRESHOLD=2, CB_OPEN_TIMEOUT=$OpenTimeout)..."
    $env:PORT = "$SafeRoutePort"
    $env:SUSTAINABILITY_URL = "http://127.0.0.1:$SustPort"
    $env:SUSTAINABILITY_TIMEOUT_MS = "500"
    $env:CB_FAILURE_THRESHOLD = "3"
    $env:CB_SUCCESS_THRESHOLD = "2"
    $env:CB_OPEN_TIMEOUT = $OpenTimeout
    $env:CB_CACHE_TTL = "5m"

    $SrProc = Start-Process -FilePath $SrBin -RedirectStandardError $SrErrLog -PassThru -NoNewWindow
    for ($i = 0; $i -lt 40; $i++) {
        try {
            Invoke-RestMethod -Uri "http://127.0.0.1:$SafeRoutePort/readyz" -TimeoutSec 1 | Out-Null
            break
        } catch { Start-Sleep -Milliseconds 250 }
    }

    Write-Output "`n--- Step 1: Healthy call (Sustainability UP) ---"
    $healthy = Invoke-RestMethod -Uri "http://127.0.0.1:$SafeRoutePort/api/v1/routes?from=riverside&to=green-park" -Headers @{ "X-Trace-Id" = "drill-healthy-1" }
    $healthy | ConvertTo-Json -Depth 6

    Write-Output "`n--- Step 2: Stop Sustainability and send 4 requests (expect CLOSED -> OPEN + cache fallback) ---"
    Invoke-SustainabilityStop
    1..4 | ForEach-Object {
        $r = Invoke-RestMethod -Uri "http://127.0.0.1:$SafeRoutePort/api/v1/routes?from=riverside&to=green-park" -Headers @{ "X-Trace-Id" = "drill-down-$_" }
        Write-Output ("  Request #{0}: source={1} degraded={2} circuitState={3} aqi={4}" -f $_, $r.airQuality.source, $r.degraded, $r.airQuality.circuitState, $r.airQuality.index)
    }

    Write-Output "`n--- Step 3: /readyz and /api/v1/circuit while OPEN ---"
    (Invoke-RestMethod -Uri "http://127.0.0.1:$SafeRoutePort/readyz") | ConvertTo-Json -Depth 5
    (Invoke-RestMethod -Uri "http://127.0.0.1:$SafeRoutePort/api/v1/circuit") | ConvertTo-Json -Depth 5

    Write-Output "`n--- Step 4: Cold-cache route while OPEN (expect source=unavailable) ---"
    $cold = Invoke-RestMethod -Uri "http://127.0.0.1:$SafeRoutePort/api/v1/routes?from=market-square&to=green-park" -Headers @{ "X-Trace-Id" = "drill-cold-1" }
    Write-Output ("  Cold-cache: source={0} degraded={1} circuitState={2}" -f $cold.airQuality.source, $cold.degraded, $cold.airQuality.circuitState)

    Write-Output "`n--- Step 5: Restart Sustainability, wait for CB_OPEN_TIMEOUT ($OpenTimeout), send 2 probes ---"
    Invoke-SustainabilityStart
    Start-Sleep -Milliseconds 3500
    1..2 | ForEach-Object {
        $p = Invoke-RestMethod -Uri "http://127.0.0.1:$SafeRoutePort/api/v1/routes?from=riverside&to=green-park" -Headers @{ "X-Trace-Id" = "drill-recover-$_" }
        Write-Output ("  Probe #{0}: source={1} degraded={2} circuitState={3}" -f $_, $p.airQuality.source, $p.degraded, $p.airQuality.circuitState)
    }

    Write-Output "`n--- Step 6: Structured JSON circuit-breaker transition logs ---"
    if (Test-Path $SrErrLog) {
        Select-String -Path $SrErrLog -Pattern "circuit_breaker_transition" | ForEach-Object { $_.Line }
    }
    Write-Output "`nDrill complete."
}
finally {
    Invoke-SustainabilityStop
    if ($SrProc -and -not $SrProc.HasExited) {
        Stop-Process -Id $SrProc.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -Recurse -Force $TmpDir -ErrorAction SilentlyContinue
}
