[CmdletBinding()]
param(
    [string]$ConfigPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path -Path $scriptDir -ChildPath "LogiHidEngine.psm1") -Force
Import-Module (Join-Path -Path $scriptDir -ChildPath "EdgeGeometry.psm1") -Force

Enable-PerMonitorDpiAwareness

$resolvedConfigPath = Resolve-LogiConfigPath -BaseDirectory $scriptDir -ExplicitPath $ConfigPath
$config = Read-LogiConfig -Path $resolvedConfigPath
$transport = if ($config.PSObject.Properties['transport'] -and $config.transport) { [string]$config.transport } else { "auto" }
$pids = if ($config.PSObject.Properties['productIds']) { $config.productIds } else { @() }

$machineRole = if ($config.PSObject.Properties['machineRole'] -and $config.machineRole) { [string]$config.machineRole } else { "(not set)" }
Write-Output ("Config File  : {0}" -f $resolvedConfigPath)
Write-Output ("Computer     : {0}" -f $env:COMPUTERNAME)
Write-Output ("Machine Role : {0}" -f $machineRole)
Write-Output ("Transport    : {0}" -f $transport)
Write-Output ""

Write-Output "=== Active Monitor Bounds (Per-Monitor DPI Aware Physical Pixels) ==="
$monitors = Get-ActiveMonitorRects
$monitors | Select-Object DeviceName, IsPrimary, Left, Top, Right, Bottom, Width, Height | Format-Table -AutoSize
$summary = Get-MonitorBoundsSummary -Monitors $monitors
Write-Output ("Global Bounds: MinX={0}, MaxX={1}, MinY={2}, MaxY={3}" -f $summary.GlobalMinX, $summary.GlobalMaxX, $summary.GlobalMinY, $summary.GlobalMaxY)
Write-Output ""

Write-Output "=== Configured Edge Triggers ==="
$config.edges.PSObject.Properties | ForEach-Object {
    [PSCustomObject]@{ Edge = $_.Name; TargetChannel = [int]$_.Value }
} | Format-Table -AutoSize

Write-Output "=== Detected Logitech HID++ 2.0 Devices (Feature 0x1814) ==="
$devices = Get-LogiHidDevices -Transport $transport -ProductIds $pids
if (@($devices).Count -eq 0) {
    Write-Output "No Logitech HID++ 2.0 Change-Host devices currently connected to this PC."
}
else {
    $devices | ForEach-Object {
        [PSCustomObject]@{
            Transport      = $_.Transport
            PID            = ("0x{0:X4}" -f $_.ProductId)
            UsagePage      = ("0x{0:X4}" -f $_.UsagePage)
            DeviceIndex    = ("0x{0:X2}" -f $_.DeviceIndex)
            Feature0x1814  = ("0x{0:X2}" -f $_.ChangeHostFeatureIndex)
            NumHosts       = $_.NumHosts
            CurrentChannel = if ($_.CurrentHost -ge 0) { $_.CurrentHost + 1 } else { "Unknown" }
        }
    } | Format-Table -AutoSize
}
