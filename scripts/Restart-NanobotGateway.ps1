#Requires -Version 5.1
<#
  Restart-NanobotGateway.ps1
  Encapsulates the full nanobot gateway restart cycle: detect -> stop -> verify-stop -> start -> verify-start.
  Used by the nanobot-restart skill so agents call one script instead of transcribing 6 code blocks.
#>
[CmdletBinding()]
param(
    [switch]$DetectOnly,
    [int]$HealthTimeout = 5,
    [int]$StartWaitSeconds = 4
)

$ErrorActionPreference = 'Stop'

$NanobotDir = Join-Path $env:USERPROFILE '.nanobot'
$StartScript = Join-Path $NanobotDir 'start-nanobot.ps1'
$StderrLog = Join-Path $NanobotDir 'logs' 'gateway.stderr.log'

# --- Helper: find gateway processes (nanobot.exe trampoline + python.exe children) ---
function Find-GatewayProcesses {
    Get-CimInstance Win32_Process | Where-Object {
        ($_.Name -eq 'nanobot.exe' -or $_.Name -eq 'python.exe') -and
        $_.CommandLine -like '*gateway*' -and
        $_.CommandLine -like '*config.json*'
    }
}

# --- Helper: health check ---
function Test-GatewayHealth {
    param([int]$Timeout = 5)
    try {
        $resp = Invoke-WebRequest -Uri 'http://127.0.0.1:18790/health' -UseBasicParsing -TimeoutSec $Timeout
        return @{ Ok = $true; StatusCode = $resp.StatusCode; Body = $resp.Content }
    } catch {
        return @{ Ok = $false; Error = $_.Exception.Message }
    }
}

# === Step 1: Detect ===
$procs = Find-GatewayProcesses
$procCount = ($procs | Measure-Object).Count
Write-Host "[Detect] Found $procCount gateway process(es)."
if ($procCount -gt 0) {
    $procs | Select-Object ProcessId, Name | Format-Table -AutoSize
}

# --- Detect-only mode (diagnostic): report and exit without stopping ---
if ($DetectOnly) {
    $health = Test-GatewayHealth -Timeout $HealthTimeout
    if ($procCount -gt 0 -and $health.Ok) {
        Write-Host "[Diagnosis] Gateway is RUNNING and HEALTHY (HTTP $($health.StatusCode)). No restart needed."
    } elseif ($procCount -eq 0) {
        Write-Host "[Diagnosis] Gateway is NOT RUNNING. Consider a cold start."
    } elseif (-not $health.Ok) {
        Write-Host "[Diagnosis] Gateway process exists but health check FAILED: $($health.Error). Restart recommended."
    }
    return
}

# === Step 2: Stop all matching processes ===
if ($procCount -gt 0) {
    Write-Host "[Stop] Stopping $procCount process(es)..."
    foreach ($p in $procs) {
        try {
            Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop
            Write-Host "  Stopped PID $($p.ProcessId) ($($p.Name))"
        } catch {
            Write-Host "  PID $($p.ProcessId): $($_.Exception.Message) (may have already exited)"
        }
    }
    Start-Sleep -Seconds 1

    # Verify all processes are gone
    $remaining = Find-GatewayProcesses
    $remainingCount = ($remaining | Measure-Object).Count
    if ($remainingCount -gt 0) {
        Write-Host "[Stop] WARNING: $remainingCount process(es) still alive after Stop-Process. Using taskkill /F /T as fallback..."
        foreach ($r in $remaining) {
            try { taskkill /F /T /PID $r.ProcessId 2>$null | Out-Null } catch {}
        }
        Start-Sleep -Seconds 1
        $remaining2 = Find-GatewayProcesses
        if (($remaining2 | Measure-Object).Count -gt 0) {
            Write-Host "[Stop] FAILED: Processes still alive after fallback. Aborting restart."
            exit 1
        }
    }
    Write-Host "[Stop] All gateway processes stopped. Port should be free."
} else {
    Write-Host "[Stop] No existing processes to stop (cold start scenario)."
}

# === Step 3: Start fresh gateway ===
if (-not (Test-Path $StartScript)) {
    Write-Host "[Start] ERROR: Start script not found at $StartScript"
    exit 1
}
Write-Host "[Start] Running idempotent start script..."
& $StartScript

# === Step 4: Verify with retry ===
Write-Host "[Verify] Waiting $StartWaitSeconds seconds for port bind..."
Start-Sleep -Seconds $StartWaitSeconds

$newProcs = Find-GatewayProcesses
$newCount = ($newProcs | Measure-Object).Count
Write-Host "[Verify] Found $newCount new gateway process(es)."
if ($newCount -gt 0) {
    $newProcs | Select-Object ProcessId, Name | Format-Table -AutoSize
}

# Health check with one retry
$health = Test-GatewayHealth -Timeout $HealthTimeout
if (-not $health.Ok) {
    Write-Host "[Verify] First health check failed ($($health.Error)). Retrying in 5 seconds..."
    Start-Sleep -Seconds 5
    $health = Test-GatewayHealth -Timeout $HealthTimeout
}

if ($health.Ok -and $health.StatusCode -eq 200) {
    Write-Host "[Verify] SUCCESS: Gateway is healthy (HTTP $($health.StatusCode) $($health.Body))"
    Write-Host "[Result] RESTART PASSED"
} else {
    Write-Host "[Verify] FAILED: Health check did not return 200."
    Write-Host "[Verify] Last 15 lines of stderr log:"
    if (Test-Path $StderrLog) {
        Get-Content $StderrLog -Tail 15
    } else {
        Write-Host "  (stderr log not found at $StderrLog)"
    }
    Write-Host "[Result] RESTART FAILED"
    exit 1
}
