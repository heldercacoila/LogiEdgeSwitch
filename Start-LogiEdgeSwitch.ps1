[CmdletBinding()]
param(
    [string]$ConfigPath,
    [switch]$EnableLog
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path -Path $scriptDir -ChildPath "LogiHidEngine.psm1") -Force
Import-Module (Join-Path -Path $scriptDir -ChildPath "EdgeGeometry.psm1") -Force

if (-not ([System.Management.Automation.PSTypeName]'TrayIconHelper').Type) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class TrayIconHelper {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool DestroyIcon(IntPtr hIcon);
}
"@
}

# Single-instance guard
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, "Local\LogiEdgeSwitch_SingleInstance", [ref]$createdNew)
if (-not $createdNew) {
    [System.Windows.Forms.MessageBox]::Show(
        "LogiEdgeSwitch is already running in the system tray.",
        "LogiEdgeSwitch",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information
    ) | Out-Null
    exit 0
}

Enable-PerMonitorDpiAwareness

$script:logFile = if ($EnableLog) { Join-Path -Path $scriptDir -ChildPath "edge_switch.log" } else { "" }

function Write-TrayLog {
    param([string]$Message)
    if (-not [string]::IsNullOrWhiteSpace($script:logFile)) {
        $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"), $Message
        Add-Content -LiteralPath $script:logFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    }
}

function New-StatusIcon {
    param([System.Drawing.Color]$FillColor)

    $bmp = New-Object System.Drawing.Bitmap(16, 16)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $gfx.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $gfx.Clear([System.Drawing.Color]::Transparent)
        $bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 24, 24, 27))
        $fgBrush = New-Object System.Drawing.SolidBrush($FillColor)
        $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 228, 228, 231), 1.2)
        try {
            $gfx.FillEllipse($bgBrush, 1, 1, 14, 14)
            $gfx.FillEllipse($fgBrush, 3, 3, 10, 10)
            $gfx.DrawEllipse($pen, 1, 1, 14, 14)
        }
        finally {
            $bgBrush.Dispose()
            $fgBrush.Dispose()
            $pen.Dispose()
        }
    }
    finally {
        $gfx.Dispose()
    }

    $hIcon = $bmp.GetHicon()
    $icon = [System.Drawing.Icon]::FromHandle($hIcon)
    $cloned = [System.Drawing.Icon]$icon.Clone()
    $icon.Dispose()
    [TrayIconHelper]::DestroyIcon($hIcon) | Out-Null
    $bmp.Dispose()
    return $cloned
}

function Convert-EdgesToHashtable {
    param($EdgesObject)
    $map = @{}
    foreach ($prop in $EdgesObject.PSObject.Properties) {
        $map[$prop.Name.ToLowerInvariant()] = [int]$prop.Value
    }
    return $map
}

function Get-ChannelLabel {
    param($Config, [int]$Channel)
    $key = [string]$Channel
    if ($Config.PSObject.Properties['channels'] -and $Config.channels -and $Config.channels.PSObject.Properties[$key]) {
        return [string]$Config.channels.PSObject.Properties[$key].Value
    }
    return "PC $Channel"
}

function Set-SafeTooltip {
    param($NotifyIcon, [string]$Text)
    if ($Text.Length -gt 63) {
        $NotifyIcon.Text = $Text.Substring(0, 63)
    }
    else {
        $NotifyIcon.Text = $Text
    }
}

$resolvedConfigPath = Resolve-LogiConfigPath -BaseDirectory $scriptDir -ExplicitPath $ConfigPath
$script:config = Read-LogiConfig -Path $resolvedConfigPath
$script:edgeMap = Convert-EdgesToHashtable -EdgesObject $script:config.edges
$script:monitors = Get-ActiveMonitorRects
$script:triggerState = New-EdgeTriggerState
$script:paused = $false
$script:stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$script:lastMonitorRefreshMs = [int64]0

$activeIcon = New-StatusIcon -FillColor ([System.Drawing.Color]::FromArgb(255, 34, 197, 94))
$pausedIcon = New-StatusIcon -FillColor ([System.Drawing.Color]::FromArgb(255, 245, 158, 11))

$notifyIcon = New-Object System.Windows.Forms.NotifyIcon
$notifyIcon.Icon = $activeIcon
$notifyIcon.Visible = $true

$contextMenu = New-Object System.Windows.Forms.ContextMenuStrip
$itemStatus = New-Object System.Windows.Forms.ToolStripMenuItem("Status: Active")
$itemStatus.Enabled = $false
$itemTogglePause = New-Object System.Windows.Forms.ToolStripMenuItem("Pause")
$sep1 = New-Object System.Windows.Forms.ToolStripSeparator
$itemPc1 = New-Object System.Windows.Forms.ToolStripMenuItem("Switch to " + (Get-ChannelLabel -Config $script:config -Channel 1))
$itemPc2 = New-Object System.Windows.Forms.ToolStripMenuItem("Switch to " + (Get-ChannelLabel -Config $script:config -Channel 2))
$itemPc3 = New-Object System.Windows.Forms.ToolStripMenuItem("Switch to " + (Get-ChannelLabel -Config $script:config -Channel 3))
$sep2 = New-Object System.Windows.Forms.ToolStripSeparator
$itemRefresh = New-Object System.Windows.Forms.ToolStripMenuItem("Refresh Monitors & Config")
$itemExit = New-Object System.Windows.Forms.ToolStripMenuItem("Exit")

$contextMenu.Items.AddRange(@(
    $itemStatus,
    $itemTogglePause,
    $sep1,
    $itemPc1,
    $itemPc2,
    $itemPc3,
    $sep2,
    $itemRefresh,
    $itemExit
))
$notifyIcon.ContextMenuStrip = $contextMenu

function Update-TrayPresentation {
    $edgeDesc = (@($script:edgeMap.GetEnumerator() | Sort-Object Key | ForEach-Object { "{0}->PC{1}" -f $_.Key, $_.Value })) -join " "
    if ($script:paused) {
        $notifyIcon.Icon = $pausedIcon
        $itemStatus.Text = "Status: Paused"
        $itemTogglePause.Text = "Resume"
        Set-SafeTooltip -NotifyIcon $notifyIcon -Text ("LogiEdgeSwitch (Paused) | {0}" -f $edgeDesc)
    }
    else {
        $notifyIcon.Icon = $activeIcon
        $itemStatus.Text = "Status: Active ($($script:monitors.Count) monitors)"
        $itemTogglePause.Text = "Pause"
        Set-SafeTooltip -NotifyIcon $notifyIcon -Text ("LogiEdgeSwitch | {0}" -f $edgeDesc)
    }
}

$ctrlReleaseTimer = New-Object System.Windows.Forms.Timer
$ctrlReleaseTimer.Interval = if ($script:config.PSObject.Properties['postSwitchCtrlReleaseDelayMs']) { [int]$script:config.postSwitchCtrlReleaseDelayMs } else { 250 }
$ctrlReleaseTimer.Add_Tick({
    $ctrlReleaseTimer.Stop()
    [EdgeWin32Native]::ReleaseCtrlKeys() | Out-Null
    Write-TrayLog "Post-switch synthetic Ctrl KEYUP sent."
})

function Invoke-SafeHostSwitch {
    param(
        [int]$TargetChannel,
        [string]$Reason = "manual",
        [string]$TriggeredEdge = "",
        $TriggerMonitor = $null,
        [int]$CursorX = 0,
        [int]$CursorY = 0
    )

    try {
        if (-not [string]::IsNullOrWhiteSpace($TriggeredEdge) -and $null -ne $TriggerMonitor) {
            $nudgePx = if ($script:config.PSObject.Properties['nudgePx']) { [int]$script:config.nudgePx } else { 50 }
            $nudged = Get-NudgedCursorPoint -Edge $TriggeredEdge -CursorX $CursorX -CursorY $CursorY -Monitor $TriggerMonitor -NudgePx $nudgePx
            [EdgeWin32Native]::SetCursorPosition($nudged.X, $nudged.Y) | Out-Null
        }

        [EdgeWin32Native]::ReleaseCtrlKeys() | Out-Null
        Start-Sleep -Milliseconds 30

        $transport = if ($script:config.PSObject.Properties['transport'] -and $script:config.transport) { [string]$script:config.transport } else { "auto" }
        $pids = if ($script:config.PSObject.Properties['productIds']) { $script:config.productIds } else { @() }
        $switchRetries = if ($script:config.PSObject.Properties['switchRetries']) { [int]$script:config.switchRetries } else { 3 }
        $verifyDelayMs = if ($script:config.PSObject.Properties['switchVerifyDelayMs']) { [int]$script:config.switchVerifyDelayMs } else { 300 }

        $results = Invoke-LogiHostSwitch -Channel $TargetChannel -Transport $transport -ProductIds $pids -SwitchRetries $switchRetries -VerifyDelayMs $verifyDelayMs
        $okCount = @($results | Where-Object { $_.Success }).Count
        $detail = (@($results | ForEach-Object { "0x{0:X4}(att={1},ver={2})" -f $_.ProductId, $_.Attempts, $_.VerifiedDisconnected })) -join ", "
        Write-TrayLog ("Switched to channel {0} (reason={1}, devices={2}/{3} [{4}])" -f $TargetChannel, $Reason, $okCount, @($results).Count, $detail)

        $ctrlReleaseTimer.Stop()
        $ctrlReleaseTimer.Start()
    }
    catch {
        Write-TrayLog ("Switch error: {0}" -f $_.Exception.Message)
    }
}

$toggleAction = {
    $script:paused = -not $script:paused
    $script:triggerState = New-EdgeTriggerState
    Update-TrayPresentation
    Write-TrayLog ("State changed: Paused={0}" -f $script:paused)
}

$itemTogglePause.Add_Click($toggleAction)
$notifyIcon.Add_DoubleClick($toggleAction)

$itemPc1.Add_Click({ Invoke-SafeHostSwitch -TargetChannel 1 -Reason "tray-menu" })
$itemPc2.Add_Click({ Invoke-SafeHostSwitch -TargetChannel 2 -Reason "tray-menu" })
$itemPc3.Add_Click({ Invoke-SafeHostSwitch -TargetChannel 3 -Reason "tray-menu" })

$itemRefresh.Add_Click({
    try {
        $script:config = Read-LogiConfig -Path $resolvedConfigPath
        $script:edgeMap = Convert-EdgesToHashtable -EdgesObject $script:config.edges
        $script:monitors = Get-ActiveMonitorRects
        $script:triggerState = New-EdgeTriggerState
        Update-TrayPresentation
        Write-TrayLog ("Reloaded config and monitors ({0} active)." -f $script:monitors.Count)
    }
    catch {
        [System.Windows.Forms.MessageBox]::Show(
            "Failed to reload configuration: " + $_.Exception.Message,
            "LogiEdgeSwitch Error",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
})

$displayChangedHandler = [System.EventHandler]{
    param($sender, $eventArgs)
    $script:monitors = Get-ActiveMonitorRects
    $script:triggerState = New-EdgeTriggerState
    Update-TrayPresentation
    Write-TrayLog ("DisplaySettingsChanged -> refreshed monitors ({0} active)." -f $script:monitors.Count)
}
[Microsoft.Win32.SystemEvents]::add_DisplaySettingsChanged($displayChangedHandler)

$pollTimer = New-Object System.Windows.Forms.Timer
$pollTimer.Interval = if ($script:config.PSObject.Properties['pollIntervalMs']) { [int]$script:config.pollIntervalMs } else { 25 }

$pollTimer.Add_Tick({
    if ($script:paused) {
        return
    }

    $nowMs = $script:stopwatch.ElapsedMilliseconds
    $refreshMs = if ($script:config.PSObject.Properties['monitorRefreshMs']) { [int]$script:config.monitorRefreshMs } else { 2000 }
    if (($nowMs - $script:lastMonitorRefreshMs) -ge $refreshMs) {
        $script:monitors = Get-ActiveMonitorRects
        $script:lastMonitorRefreshMs = $nowMs
    }

    $inputSnap = [EdgeWin32Native]::GetInputSnapshot()
    if (-not $inputSnap.CtrlDown) {
        if ($script:triggerState.DwellStartMs -ge 0) {
            $script:triggerState.PendingEdge = ""
            $script:triggerState.DwellStartMs = [int64]-1
        }
        return
    }

    $pt = [EdgeWin32Native]::GetCursorPosition()
    $edgeTol = if ($script:config.PSObject.Properties['edgeTolerancePx']) { [int]$script:config.edgeTolerancePx } else { 2 }
    $alignTol = if ($script:config.PSObject.Properties['alignTolerancePx']) { [int]$script:config.alignTolerancePx } else { 50 }
    $dwellMs = if ($script:config.PSObject.Properties['dwellMs']) { [int]$script:config.dwellMs } else { 150 }
    $cooldownMs = if ($script:config.PSObject.Properties['cooldownMs']) { [int]$script:config.cooldownMs } else { 1500 }

    $edgeMatch = Find-ActiveOuterEdge `
        -Monitors $script:monitors `
        -CursorX $pt.X `
        -CursorY $pt.Y `
        -ConfiguredEdges $script:edgeMap `
        -EdgeTolerancePx $edgeTol `
        -AlignTolerancePx $alignTol

    $step = Step-EdgeTriggerState `
        -State $script:triggerState `
        -NowMs $nowMs `
        -CtrlDown $inputSnap.CtrlDown `
        -OtherKeyOrModifierDown $inputSnap.OtherKeyOrModifierDown `
        -OuterEdgeMatch $edgeMatch `
        -DwellMs $dwellMs `
        -CooldownMs $cooldownMs

    if ($step.Triggered) {
        Invoke-SafeHostSwitch `
            -TargetChannel $step.TargetChannel `
            -Reason ("edge:" + $step.Edge) `
            -TriggeredEdge $step.Edge `
            -TriggerMonitor $step.Monitor `
            -CursorX $pt.X `
            -CursorY $pt.Y
    }
})

$itemExit.Add_Click({
    $pollTimer.Stop()
    $ctrlReleaseTimer.Stop()
    [System.Windows.Forms.Application]::ExitThread()
})

Update-TrayPresentation
Write-TrayLog ("Started LogiEdgeSwitch with config '{0}' ({1} active monitors)." -f $resolvedConfigPath, $script:monitors.Count)

try {
    $pollTimer.Start()
    [System.Windows.Forms.Application]::Run()
}
finally {
    $pollTimer.Stop()
    $pollTimer.Dispose()
    $ctrlReleaseTimer.Stop()
    $ctrlReleaseTimer.Dispose()
    [Microsoft.Win32.SystemEvents]::remove_DisplaySettingsChanged($displayChangedHandler)
    $notifyIcon.Visible = $false
    $notifyIcon.Dispose()
    $contextMenu.Dispose()
    $activeIcon.Dispose()
    $pausedIcon.Dispose()
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
