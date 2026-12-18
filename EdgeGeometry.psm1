Set-StrictMode -Version Latest

if (-not ([System.Management.Automation.PSTypeName]'EdgeWin32Native').Type) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class MonitorRectInfo {
    public int Left;
    public int Top;
    public int Right;
    public int Bottom;
    public bool IsPrimary;
    public string DeviceName;
    public int Width { get { return Right - Left; } }
    public int Height { get { return Bottom - Top; } }
}

public struct CursorPoint {
    public int X;
    public int Y;
}

public class InputSnapshot {
    public bool CtrlDown;
    public bool LeftCtrlDown;
    public bool RightCtrlDown;
    public bool OtherKeyOrModifierDown;
}

public static class EdgeWin32Native {
    private const uint MONITORINFOF_PRIMARY = 1;
    private const uint INPUT_KEYBOARD = 1;
    private const uint KEYEVENTF_EXTENDEDKEY = 0x0001;
    private const uint KEYEVENTF_KEYUP = 0x0002;
    private const uint MAPVK_VK_TO_VSC = 0;

    private const int VK_LBUTTON = 0x01;
    private const int VK_RBUTTON = 0x02;
    private const int VK_MBUTTON = 0x04;
    private const int VK_TAB = 0x09;
    private const int VK_RETURN = 0x0D;
    private const int VK_SHIFT = 0x10;
    private const int VK_MENU = 0x12;
    private const int VK_ESCAPE = 0x1B;
    private const int VK_SPACE = 0x20;
    private const int VK_LWIN = 0x5B;
    private const int VK_RWIN = 0x5C;
    private const int VK_LCONTROL = 0xA2;
    private const int VK_RCONTROL = 0xA3;

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct MONITORINFOEX {
        public int cbSize;
        public RECT rcMonitor;
        public RECT rcWork;
        public uint dwFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string szDevice;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct INPUT {
        public uint type;
        public InputUnion U;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct InputUnion {
        [FieldOffset(0)]
        public MOUSEINPUT mi;
        [FieldOffset(0)]
        public KEYBDINPUT ki;
        [FieldOffset(0)]
        public HARDWAREINPUT hi;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MOUSEINPUT {
        public int dx;
        public int dy;
        public uint mouseData;
        public uint dwFlags;
        public uint time;
        public UIntPtr dwExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct KEYBDINPUT {
        public ushort wVk;
        public ushort wScan;
        public uint dwFlags;
        public uint time;
        public UIntPtr dwExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct HARDWAREINPUT {
        public uint uMsg;
        public ushort wParamL;
        public ushort wParamH;
    }

    private delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdcMonitor, ref RECT lprcMonitor, IntPtr dwData);

    [DllImport("user32.dll")]
    private static extern bool SetProcessDpiAwarenessContext(IntPtr dpiContext);

    [DllImport("user32.dll")]
    private static extern bool SetProcessDPIAware();

    [DllImport("user32.dll")]
    private static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumProc lpfnEnum, IntPtr dwData);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFOEX lpmi);

    [DllImport("user32.dll")]
    private static extern bool GetCursorPos(out CursorPoint lpPoint);

    [DllImport("user32.dll")]
    private static extern bool SetCursorPos(int X, int Y);

    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int vKey);

    [DllImport("user32.dll")]
    private static extern uint MapVirtualKey(uint uCode, uint uMapType);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    public static void EnablePerMonitorDpiAwareness() {
        try {
            // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
            if (SetProcessDpiAwarenessContext(new IntPtr(-4))) {
                return;
            }
        }
        catch {
        }
        try {
            SetProcessDPIAware();
        }
        catch {
        }
    }

    public static MonitorRectInfo[] GetActiveMonitorRects() {
        var list = new List<MonitorRectInfo>();
        MonitorEnumProc callback = (IntPtr hMon, IntPtr hdc, ref RECT r, IntPtr data) => {
            var mi = new MONITORINFOEX();
            mi.cbSize = Marshal.SizeOf(mi);
            if (GetMonitorInfo(hMon, ref mi)) {
                list.Add(new MonitorRectInfo {
                    Left = mi.rcMonitor.Left,
                    Top = mi.rcMonitor.Top,
                    Right = mi.rcMonitor.Right,
                    Bottom = mi.rcMonitor.Bottom,
                    IsPrimary = (mi.dwFlags & MONITORINFOF_PRIMARY) != 0,
                    DeviceName = mi.szDevice
                });
            }
            return true;
        };
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, callback, IntPtr.Zero);
        return list.ToArray();
    }

    public static CursorPoint GetCursorPosition() {
        CursorPoint pt;
        GetCursorPos(out pt);
        return pt;
    }

    public static bool SetCursorPosition(int x, int y) {
        return SetCursorPos(x, y);
    }

    private static bool IsKeyDown(int vk) {
        return (GetAsyncKeyState(vk) & 0x8000) != 0;
    }

    public static InputSnapshot GetInputSnapshot() {
        bool lCtrl = IsKeyDown(VK_LCONTROL);
        bool rCtrl = IsKeyDown(VK_RCONTROL);
        bool ctrl = lCtrl || rCtrl;

        bool other = false;
        if (ctrl) {
            if (IsKeyDown(VK_SHIFT) || IsKeyDown(VK_MENU) || IsKeyDown(VK_LWIN) || IsKeyDown(VK_RWIN) ||
                IsKeyDown(VK_LBUTTON) || IsKeyDown(VK_RBUTTON) || IsKeyDown(VK_MBUTTON) ||
                IsKeyDown(VK_TAB) || IsKeyDown(VK_RETURN) || IsKeyDown(VK_ESCAPE) || IsKeyDown(VK_SPACE)) {
                other = true;
            }
            if (!other) {
                for (int vk = 0x30; vk <= 0x39; vk++) {
                    if (IsKeyDown(vk)) { other = true; break; }
                }
            }
            if (!other) {
                for (int vk = 0x41; vk <= 0x5A; vk++) {
                    if (IsKeyDown(vk)) { other = true; break; }
                }
            }
            if (!other) {
                for (int vk = 0x70; vk <= 0x7B; vk++) {
                    if (IsKeyDown(vk)) { other = true; break; }
                }
            }
        }

        return new InputSnapshot {
            CtrlDown = ctrl,
            LeftCtrlDown = lCtrl,
            RightCtrlDown = rCtrl,
            OtherKeyOrModifierDown = other
        };
    }

    public static uint ReleaseCtrlKeys() {
        var inputs = new INPUT[2];

        inputs[0] = new INPUT {
            type = INPUT_KEYBOARD,
            U = new InputUnion {
                ki = new KEYBDINPUT {
                    wVk = VK_LCONTROL,
                    wScan = (ushort)MapVirtualKey(VK_LCONTROL, MAPVK_VK_TO_VSC),
                    dwFlags = KEYEVENTF_KEYUP,
                    time = 0,
                    dwExtraInfo = UIntPtr.Zero
                }
            }
        };

        inputs[1] = new INPUT {
            type = INPUT_KEYBOARD,
            U = new InputUnion {
                ki = new KEYBDINPUT {
                    wVk = VK_RCONTROL,
                    wScan = (ushort)MapVirtualKey(VK_RCONTROL, MAPVK_VK_TO_VSC),
                    dwFlags = KEYEVENTF_EXTENDEDKEY | KEYEVENTF_KEYUP,
                    time = 0,
                    dwExtraInfo = UIntPtr.Zero
                }
            }
        };

        return SendInput((uint)inputs.Length, inputs, Marshal.SizeOf(typeof(INPUT)));
    }
}
"@
}

function Enable-PerMonitorDpiAwareness {
    [EdgeWin32Native]::EnablePerMonitorDpiAwareness()
}

function Get-ActiveMonitorRects {
    return ,@([EdgeWin32Native]::GetActiveMonitorRects())
}

function Get-MonitorBoundsSummary {
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Monitors
    )

    if (-not $Monitors -or $Monitors.Count -eq 0) {
        throw "No active monitors provided."
    }

    $minX = [int]::MaxValue
    $maxX = [int]::MinValue
    $minY = [int]::MaxValue
    $maxY = [int]::MinValue

    foreach ($m in $Monitors) {
        if ($m.Left -lt $minX) { $minX = [int]$m.Left }
        if ($m.Right -gt $maxX) { $maxX = [int]$m.Right }
        if ($m.Top -lt $minY) { $minY = [int]$m.Top }
        if ($m.Bottom -gt $maxY) { $maxY = [int]$m.Bottom }
    }

    return [PSCustomObject]@{
        GlobalMinX = $minX
        GlobalMaxX = $maxX
        GlobalMinY = $minY
        GlobalMaxY = $maxY
    }
}

function Test-PointInsideAnyMonitor {
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Monitors,
        [int]$X,
        [int]$Y
    )

    foreach ($m in $Monitors) {
        if ($X -ge $m.Left -and $X -lt $m.Right -and $Y -ge $m.Top -and $Y -lt $m.Bottom) {
            return $true
        }
    }
    return $false
}

function Find-MonitorContainingPoint {
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Monitors,
        [int]$X,
        [int]$Y
    )

    foreach ($m in $Monitors) {
        if ($X -ge $m.Left -and $X -lt $m.Right -and $Y -ge $m.Top -and $Y -lt $m.Bottom) {
            return $m
        }
    }
    # Fallback inclusive check for boundary coordinates
    foreach ($m in $Monitors) {
        if ($X -ge $m.Left -and $X -le $m.Right -and $Y -ge $m.Top -and $Y -le $m.Bottom) {
            return $m
        }
    }
    return $null
}

function Find-ActiveOuterEdge {
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Monitors,
        [Parameter(Mandatory = $true)]
        [int]$CursorX,
        [Parameter(Mandatory = $true)]
        [int]$CursorY,
        [Parameter(Mandatory = $true)]
        [hashtable]$ConfiguredEdges,
        [int]$EdgeTolerancePx = 2,
        [int]$AlignTolerancePx = 50
    )

    if (-not $Monitors -or $Monitors.Count -eq 0 -or -not $ConfiguredEdges -or $ConfiguredEdges.Count -eq 0) {
        return $null
    }

    $summary = Get-MonitorBoundsSummary -Monitors $Monitors
    $mon = Find-MonitorContainingPoint -Monitors $Monitors -X $CursorX -Y $CursorY
    if (-not $mon) {
        return $null
    }

    if ($ConfiguredEdges.ContainsKey("left")) {
        $isOuterBand = ($mon.Left -le ($summary.GlobalMinX + $AlignTolerancePx))
        $atEdge = ($CursorX -le ($mon.Left + $EdgeTolerancePx))
        if ($isOuterBand -and $atEdge -and -not (Test-PointInsideAnyMonitor -Monitors $Monitors -X ($mon.Left - 5) -Y $CursorY)) {
            return [PSCustomObject]@{
                Edge          = "left"
                TargetChannel = [int]$ConfiguredEdges["left"]
                Monitor       = $mon
            }
        }
    }

    if ($ConfiguredEdges.ContainsKey("right")) {
        $isOuterBand = ($mon.Right -ge ($summary.GlobalMaxX - $AlignTolerancePx))
        $atEdge = ($CursorX -ge ($mon.Right - 1 - $EdgeTolerancePx))
        if ($isOuterBand -and $atEdge -and -not (Test-PointInsideAnyMonitor -Monitors $Monitors -X ($mon.Right + 5) -Y $CursorY)) {
            return [PSCustomObject]@{
                Edge          = "right"
                TargetChannel = [int]$ConfiguredEdges["right"]
                Monitor       = $mon
            }
        }
    }

    if ($ConfiguredEdges.ContainsKey("top")) {
        $isOuterBand = ($mon.Top -le ($summary.GlobalMinY + $AlignTolerancePx))
        $atEdge = ($CursorY -le ($mon.Top + $EdgeTolerancePx))
        if ($isOuterBand -and $atEdge -and -not (Test-PointInsideAnyMonitor -Monitors $Monitors -X $CursorX -Y ($mon.Top - 5))) {
            return [PSCustomObject]@{
                Edge          = "top"
                TargetChannel = [int]$ConfiguredEdges["top"]
                Monitor       = $mon
            }
        }
    }

    if ($ConfiguredEdges.ContainsKey("bottom")) {
        $isOuterBand = ($mon.Bottom -ge ($summary.GlobalMaxY - $AlignTolerancePx))
        $atEdge = ($CursorY -ge ($mon.Bottom - 1 - $EdgeTolerancePx))
        if ($isOuterBand -and $atEdge -and -not (Test-PointInsideAnyMonitor -Monitors $Monitors -X $CursorX -Y ($mon.Bottom + 5))) {
            return [PSCustomObject]@{
                Edge          = "bottom"
                TargetChannel = [int]$ConfiguredEdges["bottom"]
                Monitor       = $mon
            }
        }
    }

    return $null
}

function Get-NudgedCursorPoint {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Edge,
        [Parameter(Mandatory = $true)]
        [int]$CursorX,
        [Parameter(Mandatory = $true)]
        [int]$CursorY,
        [Parameter(Mandatory = $true)]
        $Monitor,
        [int]$NudgePx = 50
    )

    $x = $CursorX
    $y = $CursorY

    switch ($Edge.ToLowerInvariant()) {
        "left"   { $x = [Math]::Min($Monitor.Right - 2, $Monitor.Left + $NudgePx) }
        "right"  { $x = [Math]::Max($Monitor.Left + 1, $Monitor.Right - 1 - $NudgePx) }
        "top"    { $y = [Math]::Min($Monitor.Bottom - 2, $Monitor.Top + $NudgePx) }
        "bottom" { $y = [Math]::Max($Monitor.Top + 1, $Monitor.Bottom - 1 - $NudgePx) }
    }

    return [PSCustomObject]@{
        X = [int]$x
        Y = [int]$y
    }
}

function New-EdgeTriggerState {
    return [PSCustomObject]@{
        PendingEdge    = ""
        DwellStartMs   = [int64]-1
        LastSwitchMs   = [int64]-1000000
    }
}

function Step-EdgeTriggerState {
    param(
        [Parameter(Mandatory = $true)]
        $State,
        [Parameter(Mandatory = $true)]
        [int64]$NowMs,
        [Parameter(Mandatory = $true)]
        [bool]$CtrlDown,
        [Parameter(Mandatory = $true)]
        [bool]$OtherKeyOrModifierDown,
        $OuterEdgeMatch,
        [int]$DwellMs = 150,
        [int]$CooldownMs = 1500
    )

    if (($NowMs - $State.LastSwitchMs) -lt $CooldownMs) {
        $State.PendingEdge = ""
        $State.DwellStartMs = [int64]-1
        return [PSCustomObject]@{
            Triggered     = $false
            Edge          = ""
            TargetChannel = 0
            Monitor       = $null
        }
    }

    if (-not $CtrlDown -or $OtherKeyOrModifierDown -or $null -eq $OuterEdgeMatch) {
        $State.PendingEdge = ""
        $State.DwellStartMs = [int64]-1
        return [PSCustomObject]@{
            Triggered     = $false
            Edge          = ""
            TargetChannel = 0
            Monitor       = $null
        }
    }

    if ($State.PendingEdge -ne $OuterEdgeMatch.Edge -or $State.DwellStartMs -lt 0) {
        $State.PendingEdge = $OuterEdgeMatch.Edge
        $State.DwellStartMs = $NowMs
    }

    if (($NowMs - $State.DwellStartMs) -ge $DwellMs) {
        $State.PendingEdge = ""
        $State.DwellStartMs = [int64]-1
        $State.LastSwitchMs = $NowMs
        return [PSCustomObject]@{
            Triggered     = $true
            Edge          = $OuterEdgeMatch.Edge
            TargetChannel = $OuterEdgeMatch.TargetChannel
            Monitor       = $OuterEdgeMatch.Monitor
        }
    }

    return [PSCustomObject]@{
        Triggered     = $false
        Edge          = $OuterEdgeMatch.Edge
        TargetChannel = $OuterEdgeMatch.TargetChannel
        Monitor       = $OuterEdgeMatch.Monitor
    }
}

Export-ModuleMember -Function @(
    'Enable-PerMonitorDpiAwareness',
    'Get-ActiveMonitorRects',
    'Get-MonitorBoundsSummary',
    'Test-PointInsideAnyMonitor',
    'Find-MonitorContainingPoint',
    'Find-ActiveOuterEdge',
    'Get-NudgedCursorPoint',
    'New-EdgeTriggerState',
    'Step-EdgeTriggerState'
)
