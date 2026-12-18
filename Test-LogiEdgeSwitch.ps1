[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path -Path $scriptDir -ChildPath "LogiHidEngine.psm1") -Force
Import-Module (Join-Path -Path $scriptDir -ChildPath "EdgeGeometry.psm1") -Force

$passed = 0
$failed = 0

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) {
        throw "Assertion failed: $Message"
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ($Expected -ne $Actual) {
        throw "Assertion failed: $Message (Expected: '$Expected', Actual: '$Actual')"
    }
}

function Invoke-TestCase {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        Write-Output ("[PASS] {0}" -f $Name)
        $script:passed++
    }
    catch {
        Write-Output ("[FAIL] {0} -> {1}" -f $Name, $_.Exception.Message)
        $script:failed++
    }
}

function New-Rect {
    param([int]$Left, [int]$Top, [int]$Right, [int]$Bottom, [string]$Name = "MON")
    return [PSCustomObject]@{
        Left       = $Left
        Top        = $Top
        Right      = $Right
        Bottom     = $Bottom
        Width      = ($Right - $Left)
        Height     = ($Bottom - $Top)
        IsPrimary  = ($Left -eq 0 -and $Top -eq 0)
        DeviceName = $Name
    }
}

$centerEdges = @{ left = 3; right = 1 }

# Representative multi-monitor layouts (including stacked left displays)
$layoutFourStacked = @(
    (New-Rect -Left -1920 -Top 778  -Right 0    -Bottom 1978 -Name "BottomLeft"),
    (New-Rect -Left -1920 -Top -302 -Right 0    -Bottom 778  -Name "TopLeft"),
    (New-Rect -Left 0     -Top 0    -Right 1920 -Bottom 1080 -Name "Center"),
    (New-Rect -Left 1920  -Top 0    -Right 3840 -Bottom 1080 -Name "Right")
)

$layoutTwoMonitor = @(
    (New-Rect -Left -1920 -Top 778  -Right 0    -Bottom 1978 -Name "BottomLeft"),
    (New-Rect -Left 0     -Top 0    -Right 1920 -Bottom 1080 -Name "Center")
)

$layoutThreeMonitor = @(
    (New-Rect -Left -1920 -Top 0    -Right 0    -Bottom 1200 -Name "Left"),
    (New-Rect -Left 0     -Top 0    -Right 1920 -Bottom 1080 -Name "Center"),
    (New-Rect -Left 1920  -Top 0    -Right 3840 -Bottom 1080 -Name "Right")
)

Invoke-TestCase "All 4 PC config files parse and validate cleanly" {
    $cMain = Read-LogiConfig -Path (Join-Path $scriptDir "config.json")
    $cPc1 = Read-LogiConfig -Path (Join-Path $scriptDir "configs\config.PC1_Right.json")
    $cPc2 = Read-LogiConfig -Path (Join-Path $scriptDir "configs\config.PC2_Center.json")
    $cPc3 = Read-LogiConfig -Path (Join-Path $scriptDir "configs\config.PC3_Left.json")

    Assert-Equal 3 ([int]$cMain.edges.left) "Main left -> 3"
    Assert-Equal 1 ([int]$cMain.edges.right) "Main right -> 1"
    Assert-Equal 2 ([int]$cPc1.edges.left) "PC1_Right left -> 2"
    Assert-Equal 3 ([int]$cPc2.edges.left) "PC2_Center left -> 3"
    Assert-Equal 2 ([int]$cPc3.edges.right) "PC3_Left right -> 2"
}

Invoke-TestCase "Read-LogiConfig rejects invalid edge names and out-of-range channels" {
    $tempDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ("les_test_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
    try {
        $badEdge = Join-Path $tempDir "bad_edge.json"
        '{"edges":{"diagonal":1}}' | Set-Content -LiteralPath $badEdge -Encoding UTF8
        $threw1 = $false
        try { $null = Read-LogiConfig -Path $badEdge } catch { $threw1 = $_.Exception.Message -like "*unsupported edge*" }
        Assert-True $threw1 "Should reject unsupported edge"

        $badCh = Join-Path $tempDir "bad_ch.json"
        '{"edges":{"left":4}}' | Set-Content -LiteralPath $badCh -Encoding UTF8
        $threw2 = $false
        try { $null = Read-LogiConfig -Path $badCh } catch { $threw2 = $_.Exception.Message -like "*invalid channel*" }
        Assert-True $threw2 "Should reject channel 4"
    }
    finally {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-TestCase "Resolve-LogiConfigPath prefers machine-specific config over config.json" {
    $tempDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ("les_test_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
    try {
        '{"edges":{"left":2}}' | Set-Content -LiteralPath (Join-Path $tempDir "config.json") -Encoding UTF8
        $p1 = Resolve-LogiConfigPath -BaseDirectory $tempDir -ComputerName "PC-LEFT"
        Assert-True ($p1.EndsWith("config.json")) "Should fallback to config.json"

        '{"edges":{"right":2}}' | Set-Content -LiteralPath (Join-Path $tempDir "config.PC-LEFT.json") -Encoding UTF8
        $p2 = Resolve-LogiConfigPath -BaseDirectory $tempDir -ComputerName "PC-LEFT"
        Assert-True ($p2.EndsWith("config.PC-LEFT.json")) "Should prefer config.PC-LEFT.json"
    }
    finally {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-TestCase "Minimal config with only required 'edges' field validates cleanly" {
    $tempDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ("les_test_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
    try {
        $minPath = Join-Path $tempDir "minimal.json"
        '{"edges":{"left":3,"right":1}}' | Set-Content -LiteralPath $minPath -Encoding UTF8
        $cfg = Read-LogiConfig -Path $minPath
        Assert-Equal 3 ([int]$cfg.edges.left) "Minimal config left -> 3"
        Assert-Equal 1 ([int]$cfg.edges.right) "Minimal config right -> 1"
    }
    finally {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-TestCase "Four-monitor stacked layout: both stacked left monitors trigger Left -> PC 3" {
    $topLeftHit = Find-ActiveOuterEdge -Monitors $layoutFourStacked -CursorX -1920 -CursorY 100 -ConfiguredEdges $centerEdges
    Assert-True ($null -ne $topLeftHit) "TopLeft outer left edge must match"
    Assert-Equal "left" $topLeftHit.Edge "TopLeft edge"
    Assert-Equal 3 $topLeftHit.TargetChannel "TopLeft target channel"

    $bottomLeftHit = Find-ActiveOuterEdge -Monitors $layoutFourStacked -CursorX -1919 -CursorY 1200 -ConfiguredEdges $centerEdges
    Assert-True ($null -ne $bottomLeftHit) "BottomLeft outer left edge must match"
    Assert-Equal "left" $bottomLeftHit.Edge "BottomLeft edge"
    Assert-Equal 3 $bottomLeftHit.TargetChannel "BottomLeft target channel"

    $rightHit = Find-ActiveOuterEdge -Monitors $layoutFourStacked -CursorX 3839 -CursorY 500 -ConfiguredEdges $centerEdges
    Assert-True ($null -ne $rightHit) "Right outer edge must match"
    Assert-Equal "right" $rightHit.Edge "Right edge"
    Assert-Equal 1 $rightHit.TargetChannel "Right target channel"
}

Invoke-TestCase "Stacked layout: slight horizontal misalignment between stacked left monitors still triggers Left on both" {
    $misaligned = @(
        (New-Rect -Left -1900 -Top 778  -Right 20   -Bottom 1978 -Name "BottomLeft"),
        (New-Rect -Left -1920 -Top -302 -Right 0    -Bottom 778  -Name "TopLeft"),
        (New-Rect -Left 0     -Top 0    -Right 1920 -Bottom 1080 -Name "Center")
    )
    $bottomLeftHit = Find-ActiveOuterEdge -Monitors $misaligned -CursorX -1900 -CursorY 1200 -ConfiguredEdges $centerEdges -AlignTolerancePx 50
    Assert-True ($null -ne $bottomLeftHit) "Slightly misaligned BottomLeft left edge must still trigger"
    Assert-Equal 3 $bottomLeftHit.TargetChannel "Misaligned BottomLeft target channel"
}

Invoke-TestCase "Multi-monitor layouts: crossing internal monitor seams never triggers a host switch" {
    Assert-True ($null -eq (Find-ActiveOuterEdge -Monitors $layoutFourStacked -CursorX 0 -CursorY 900 -ConfiguredEdges $centerEdges)) "Center left seam at X=0 must not trigger"
    Assert-True ($null -eq (Find-ActiveOuterEdge -Monitors $layoutFourStacked -CursorX -1 -CursorY 900 -ConfiguredEdges $centerEdges)) "BottomLeft right seam at X=-1 must not trigger"
    Assert-True ($null -eq (Find-ActiveOuterEdge -Monitors $layoutFourStacked -CursorX 1919 -CursorY 500 -ConfiguredEdges $centerEdges)) "Center right seam at X=1919 must not trigger in 4-monitor layout"
    Assert-True ($null -eq (Find-ActiveOuterEdge -Monitors $layoutFourStacked -CursorX 1920 -CursorY 500 -ConfiguredEdges $centerEdges)) "Right left seam at X=1920 must not trigger in 4-monitor layout"
    Assert-True ($null -eq (Find-ActiveOuterEdge -Monitors $layoutThreeMonitor -CursorX 1919 -CursorY 500 -ConfiguredEdges $centerEdges)) "Center right seam at X=1919 must not trigger in 3-monitor layout"
}

Invoke-TestCase "Two-monitor layout: Center right edge becomes Right -> PC 1, and vertical gap above BottomLeft never false-triggers Left" {
    $rightHit = Find-ActiveOuterEdge -Monitors $layoutTwoMonitor -CursorX 1919 -CursorY 500 -ConfiguredEdges $centerEdges
    Assert-True ($null -ne $rightHit) "Center right edge must trigger in 2-monitor layout"
    Assert-Equal "right" $rightHit.Edge "2-monitor right edge"
    Assert-Equal 1 $rightHit.TargetChannel "2-monitor right channel"

    $gapCheck = Find-ActiveOuterEdge -Monitors $layoutTwoMonitor -CursorX 0 -CursorY 200 -ConfiguredEdges $centerEdges
    Assert-True ($null -eq $gapCheck) "Vertical gap on Center left edge must never false-trigger Left"
}

Invoke-TestCase "Get-NudgedCursorPoint moves cursor inward away from triggered edge" {
    $mon = $layoutFourStacked[0]
    $nLeft = Get-NudgedCursorPoint -Edge "left" -CursorX -1920 -CursorY 1000 -Monitor $mon -NudgePx 50
    Assert-Equal -1870 $nLeft.X "Left nudge X"
    Assert-Equal 1000 $nLeft.Y "Left nudge Y"

    $monR = $layoutFourStacked[3]
    $nRight = Get-NudgedCursorPoint -Edge "right" -CursorX 3839 -CursorY 500 -Monitor $monR -NudgePx 50
    Assert-Equal 3789 $nRight.X "Right nudge X"
    Assert-Equal 500 $nRight.Y "Right nudge Y"
}

Invoke-TestCase "Trigger state machine enforces dwellMs, rejects Ctrl+other-key combos, and enforces cooldownMs" {
    $state = New-EdgeTriggerState
    $match = [PSCustomObject]@{ Edge = "left"; TargetChannel = 3; Monitor = $layoutFourStacked[0] }

    # Start dwell at t=1000
    $s1 = Step-EdgeTriggerState -State $state -NowMs 1000 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    Assert-True (-not $s1.Triggered) "Must not trigger at 0ms dwell"

    # Still under dwell at t=1100
    $s2 = Step-EdgeTriggerState -State $state -NowMs 1100 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    Assert-True (-not $s2.Triggered) "Must not trigger at 100ms dwell"

    # Simulate Ctrl+C pressed at t=1120 -> must reset dwell!
    $s3 = Step-EdgeTriggerState -State $state -NowMs 1120 -CtrlDown $true -OtherKeyOrModifierDown $true -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    Assert-True (-not $s3.Triggered) "Ctrl+other key must cancel trigger"

    # Resume Ctrl alone at t=1200 -> dwell restarted from 1200, so t=1300 must not trigger yet
    $s4 = Step-EdgeTriggerState -State $state -NowMs 1200 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    $s5 = Step-EdgeTriggerState -State $state -NowMs 1300 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    Assert-True (-not $s4.Triggered -and -not $s5.Triggered) "Dwell must restart after cancellation"

    # At t=1360 (>= 150ms since 1200) -> MUST trigger!
    $s6 = Step-EdgeTriggerState -State $state -NowMs 1360 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    Assert-True $s6.Triggered "Must trigger after 160ms clean dwell"
    Assert-Equal 3 $s6.TargetChannel "Triggered target channel"

    # Within cooldown (t=2000, only 640ms elapsed) -> must NOT trigger
    $s7 = Step-EdgeTriggerState -State $state -NowMs 2000 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    $s8 = Step-EdgeTriggerState -State $state -NowMs 2200 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    Assert-True (-not $s7.Triggered -and -not $s8.Triggered) "Must respect 1500ms cooldown"

    # After cooldown (t=3000 -> dwell until t=3160) -> triggers again
    $null = Step-EdgeTriggerState -State $state -NowMs 3000 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    $s9 = Step-EdgeTriggerState -State $state -NowMs 3160 -CtrlDown $true -OtherKeyOrModifierDown $false -OuterEdgeMatch $match -DwellMs 150 -CooldownMs 1500
    Assert-True $s9.Triggered "Must trigger again after cooldown expires"
}

Invoke-TestCase "HID++ 2.0 packet builders produce valid 20-byte BLE and Receiver frames" {
    $getFeat = [LogiHidNative]::BuildGetFeatureReport(20, 0xFF, 0x1814, 0x0A)
    Assert-Equal 20 $getFeat.Length "getFeature packet length"
    Assert-Equal 0x11 $getFeat[0] "Long report ID"
    Assert-Equal 0xFF $getFeat[1] "BLE device index"
    Assert-Equal 0x00 $getFeat[2] "IRoot feature index"
    Assert-Equal 0x0A $getFeat[3] "func=0, swId=A"
    Assert-Equal 0x18 $getFeat[4] "Feature MSB 0x18"
    Assert-Equal 0x14 $getFeat[5] "Feature LSB 0x14"

    $setHost = [LogiHidNative]::BuildSetCurrentHostReport(20, 0x02, 0x0C, 0x01, 0x0C)
    Assert-Equal 20 $setHost.Length "setCurrentHost packet length"
    Assert-Equal 0x11 $setHost[0] "Long report ID"
    Assert-Equal 0x02 $setHost[1] "Receiver slot 2"
    Assert-Equal 0x0C $setHost[2] "Feature 0x1814 index 0x0C"
    Assert-Equal 0x1C $setHost[3] "func=1, swId=C"
    Assert-Equal 0x01 $setHost[4] "0-based host 1 (PC 2)"
}

Invoke-TestCase "ExecuteVerifiedSwitch succeeds on attempt 1 when all devices disconnect immediately" {
    $devs = [LogiDeviceInfo[]]@(
        (New-Object LogiDeviceInfo -Property @{ DevicePath = "mouse"; ProductId = 0xB020; Transport = "BLE"; DeviceIndex = 0xFF; ChangeHostFeatureIndex = 0x0C; ReportLength = 20 }),
        (New-Object LogiDeviceInfo -Property @{ DevicePath = "kbd";   ProductId = 0xB378; Transport = "BLE"; DeviceIndex = 0xFF; ChangeHostFeatureIndex = 0x0A; ReportLength = 20 })
    )
    $sendLog = New-Object 'System.Collections.Generic.List[string]'
    $sendFn = [System.Func[LogiDeviceInfo, byte, string]]{ param($d, $t) $sendLog.Add($d.DevicePath); return "" }
    $stillFn = [System.Func[LogiDeviceInfo, byte, bool]]{ param($d, $t) return $false }
    $sleepFn = [System.Action[int]]{ param($ms) }

    $res = [LogiHidNative]::ExecuteVerifiedSwitch($devs, 3, 3, 300, $sendFn, $stillFn, $sleepFn)
    Assert-Equal 2 $res.Length "Two results"
    Assert-Equal 2 $sendLog.Count "Each device sent once"
    Assert-Equal 1 $res[0].Attempts "Mouse attempt count"
    Assert-Equal 1 $res[1].Attempts "Keyboard attempt count"
    Assert-True ($res[0].VerifiedDisconnected -and $res[1].VerifiedDisconnected) "Both verified disconnected"
    Assert-True ($res[0].Success -and $res[1].Success) "Both succeeded"
}

Invoke-TestCase "ExecuteVerifiedSwitch selectively retries only keyboard when mouse switches on attempt 1 and keyboard stays behind" {
    $devs = [LogiDeviceInfo[]]@(
        (New-Object LogiDeviceInfo -Property @{ DevicePath = "mouse"; ProductId = 0xB020; Transport = "BLE"; DeviceIndex = 0xFF; ChangeHostFeatureIndex = 0x0C; ReportLength = 20 }),
        (New-Object LogiDeviceInfo -Property @{ DevicePath = "kbd";   ProductId = 0xB378; Transport = "BLE"; DeviceIndex = 0xFF; ChangeHostFeatureIndex = 0x0A; ReportLength = 20 })
    )
    $counts = @{ mouse = 0; kbd = 0 }
    $sendFn = [System.Func[LogiDeviceInfo, byte, string]]{
        param($d, $t)
        $counts[$d.DevicePath] = $counts[$d.DevicePath] + 1
        return ""
    }
    $stillFn = [System.Func[LogiDeviceInfo, byte, bool]]{
        param($d, $t)
        if ($d.DevicePath -eq "mouse") { return $false }
        # Keyboard remains connected until after attempt 2
        return ($counts["kbd"] -lt 2)
    }
    $sleepFn = [System.Action[int]]{ param($ms) }

    $res = [LogiHidNative]::ExecuteVerifiedSwitch($devs, 1, 3, 300, $sendFn, $stillFn, $sleepFn)
    Assert-Equal 1 $counts["mouse"] "Mouse must not be retried once verified disconnected"
    Assert-Equal 2 $counts["kbd"] "Keyboard must be selectively retried on round 2"
    Assert-Equal 1 $res[0].Attempts "Mouse attempts"
    Assert-Equal 2 $res[1].Attempts "Keyboard attempts"
    Assert-True ($res[0].VerifiedDisconnected -and $res[1].VerifiedDisconnected) "Both verified disconnected after selective retry"
    Assert-True ($res[0].Success -and $res[1].Success) "Both succeeded"
}

Invoke-TestCase "ExecuteVerifiedSwitch marks failure after exhausting switchRetries on a stuck device" {
    $devs = [LogiDeviceInfo[]]@(
        (New-Object LogiDeviceInfo -Property @{ DevicePath = "kbd"; ProductId = 0xB378; Transport = "BLE"; DeviceIndex = 0xFF; ChangeHostFeatureIndex = 0x0A; ReportLength = 20 })
    )
    $sendFn = [System.Func[LogiDeviceInfo, byte, string]]{ param($d, $t) return "" }
    $stillFn = [System.Func[LogiDeviceInfo, byte, bool]]{ param($d, $t) return $true }
    $sleepFn = [System.Action[int]]{ param($ms) }

    $res = [LogiHidNative]::ExecuteVerifiedSwitch($devs, 3, 2, 300, $sendFn, $stillFn, $sleepFn)
    Assert-Equal 3 $res[0].Attempts "1 initial attempt + 2 retries = 3 total attempts"
    Assert-True (-not $res[0].VerifiedDisconnected) "Must not report verified disconnected"
    Assert-True (-not $res[0].Success) "Must mark failure when still connected after all retries"
    Assert-True ($res[0].Error -like "*remained connected*") "Must include clear diagnostic error message"
}

Write-Output ""
Write-Output ("Summary: {0} passed, {1} failed" -f $passed, $failed)
if ($failed -gt 0) {
    exit 1
}
exit 0
