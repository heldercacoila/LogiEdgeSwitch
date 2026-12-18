[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateRange(1, 3)]
    [int]$Channel,

    [string]$ConfigPath,

    [switch]$ReleaseCtrl
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path -Path $scriptDir -ChildPath "LogiHidEngine.psm1") -Force
Import-Module (Join-Path -Path $scriptDir -ChildPath "EdgeGeometry.psm1") -Force

try {
    $resolvedConfigPath = Resolve-LogiConfigPath -BaseDirectory $scriptDir -ExplicitPath $ConfigPath
    $config = Read-LogiConfig -Path $resolvedConfigPath
    $transport = if ($config.PSObject.Properties['transport'] -and $config.transport) { [string]$config.transport } else { "auto" }
    $pids = if ($config.PSObject.Properties['productIds']) { $config.productIds } else { @() }
    $switchRetries = if ($config.PSObject.Properties['switchRetries']) { [int]$config.switchRetries } else { 3 }
    $verifyDelayMs = if ($config.PSObject.Properties['switchVerifyDelayMs']) { [int]$config.switchVerifyDelayMs } else { 300 }

    if ($ReleaseCtrl) {
        [EdgeWin32Native]::ReleaseCtrlKeys() | Out-Null
        Start-Sleep -Milliseconds 30
    }

    $results = Invoke-LogiHostSwitch -Channel $Channel -Transport $transport -ProductIds $pids -SwitchRetries $switchRetries -VerifyDelayMs $verifyDelayMs
    if (@($results).Count -eq 0) {
        Write-Warning "No compatible Logitech HID++ 2.0 (feature 0x1814) devices found."
        exit 2
    }

    foreach ($r in $results) {
        $status = if ($r.Success) { "OK" } else { "FAIL ($($r.Error))" }
        Write-Output ("[{0}] PID=0x{1:X4} Transport={2} DevIdx=0x{3:X2} FeatIdx=0x{4:X2} Attempts={5} Verified={6} -> Channel {7}" -f $status, $r.ProductId, $r.Transport, $r.DeviceIndex, $r.FeatureIndex, $r.Attempts, $r.VerifiedDisconnected, $r.TargetChannel)
    }

    if ($ReleaseCtrl) {
        Start-Sleep -Milliseconds 250
        [EdgeWin32Native]::ReleaseCtrlKeys() | Out-Null
    }

    $failedCount = @($results | Where-Object { -not $_.Success }).Count
    if ($failedCount -gt 0) {
        exit 1
    }
    exit 0
}
catch {
    Write-Error ("Failed to switch Logitech host to channel {0}: {1}" -f $Channel, $_.Exception.Message)
    exit 1
}
