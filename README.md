# LogiEdgeSwitch

Windows PowerShell + Win32 utility that switches Logitech HID++ 2.0 multi-host peripherals between paired computers when pushing the mouse cursor against an outer desktop edge while holding `Ctrl`.

Each transition is executed locally on the currently active host via Logitech HID++ 2.0 feature `0x1814` (*Change Host*). No network connectivity between computers, no firewall exceptions, no Logi Options+/Flow installation, and no administrator privileges are required.

> Scope note: Because no network channel is used between hosts, clipboard sharing and file transfer are not part of this tool.

---

## Requirements & Compatibility

- **OS:** Windows 10 or Windows 11
- **Runtime:** Windows PowerShell 5.1 (built into Windows; no external packages or modules)
- **Hardware:** Logitech peripherals implementing HID++ 2.0 feature `0x1814` (*Easy-Switch*, 3 host channels), such as MX Keys / MX Keys S / MX Mechanical, MX Vertical, MX Master 3 / 3S, MX Anywhere, Ergo K860, etc.
- **Transports:**
  - **Bluetooth LE (`UsagePage 0xFF43`, device index `0xFF`):** verified on hardware (`MX KEYS S`, `MX Vertical`).
  - **Logi Bolt / Unifying USB receivers (`UsagePage 0xFF00`, receiver slots `1..6`):** implemented per HID++ 2.0 specification; run `Get-LogiDiagnostics.ps1` on receiver hosts to confirm detection.

---

## Repository Layout

```text
LogiEdgeSwitch/
├── config.json                  # Default active configuration
├── configs/                     # Example per-PC configuration templates
│   ├── config.PC1_Right.json    # Right PC (Channel 1 -> left edge switches to Channel 2)
│   ├── config.PC2_Center.json   # Center PC (Channel 2 -> left: 3, right: 1)
│   └── config.PC3_Left.json     # Left PC (Channel 3 -> right edge switches to Channel 2)
├── LogiHidEngine.psm1           # Win32 HID++ 2.0 discovery and host-switch engine
├── EdgeGeometry.psm1            # Per-Monitor DPI-Aware v2 geometry, dwell/cooldown state machine, Ctrl release
├── Start-LogiEdgeSwitch.ps1     # Single-instance System Tray application
├── Switch-LogiHost.ps1          # One-shot CLI switcher (-Channel 1 | 2 | 3)
├── Get-LogiDiagnostics.ps1      # Reports physical monitor bounds and detected HID++ 2.0 devices
├── Install-Startup.ps1          # Creates/removes Startup folder shortcut for current user
├── Test-LogiEdgeSwitch.ps1      # Automated unit test suite
├── Start_Tray.bat               # Silent launcher invoking Start_Tray.vbs
├── Start_Tray.vbs               # Zero-window VBScript wrapper for Start-LogiEdgeSwitch.ps1
├── Switch_PC1.bat               # Direct launcher -> Channel 1
├── Switch_PC2.bat               # Direct launcher -> Channel 2
├── Switch_PC3.bat               # Direct launcher -> Channel 3
├── .gitignore
├── LICENSE
└── README.md
```

---

## Configuration Reference

### File Resolution Order

When `Start-LogiEdgeSwitch.ps1`, `Switch-LogiHost.ps1`, or `Get-LogiDiagnostics.ps1` starts, configuration is loaded in this order:

1. Explicit `-ConfigPath <path>` parameter (if passed).
2. `config.<COMPUTERNAME>.json` in the script folder (matching `$env:COMPUTERNAME`, ignored by `.gitignore`).
3. `config.json` in the script folder.

### Required Fields

| Field | Type | Valid Values | Description |
|---|---|---|---|
| `edges` | `object` | Keys: `"left"`, `"right"`, `"top"`, `"bottom"`; Values: `1`, `2`, or `3` | Maps one or more outer desktop edges on this PC to the target 1-based Logitech Easy-Switch channel. At least one entry is required for edge switching; an empty object `{}` disables edge triggers while still allowing manual Tray/CLI switches. |

Example (`edges` only — minimal valid config):

```json
{
  "edges": {
    "left": 3,
    "right": 1
  }
}
```

### Optional Fields

All fields below are optional. If omitted, the default value listed in the table is applied automatically.

| Field | Type | Default | Valid Values | Description |
|---|---|---|---|---|
| `machineRole` | `string` | `""` | Any label | Informational label printed by `Get-LogiDiagnostics.ps1` (e.g., `"PC2_Center"`). |
| `localChannel` | `integer` | `null` | `1`, `2`, `3` | Informational note indicating which Logitech channel is paired to this PC. |
| `transport` | `string` | `"auto"` | `"auto"`, `"ble"`, `"receiver"` (or `"dongle"`) | Restricts HID++ discovery. `"auto"` probes both Bluetooth LE (`0xFF43`) and Logi Bolt / Unifying receivers (`0xFF00`). |
| `productIds` | `array` | `[]` | Hex strings (e.g., `["0xB378", "0xB020"]`) or decimal integers | Optional USB/BLE PID allowlist (under Logitech VID `0x046D`). An empty array `[]` targets every connected Logitech device exposing feature `0x1814`. |
| `edgeTolerancePx` | `integer` | `2` | `>= 0` | Distance in physical pixels from the outer monitor edge considered "at the edge". |
| `alignTolerancePx` | `integer` | `50` | `>= 0` | Alignment tolerance in physical pixels for stacked multi-monitor layouts. Any monitor whose outer edge lies within `alignTolerancePx` of the global desktop extreme (`GlobalMinX`, `GlobalMaxX`, `GlobalMinY`, `GlobalMaxY`) is treated as an active outer boundary. |
| `dwellMs` | `integer` | `150` | `>= 0` | Milliseconds the cursor must remain on the outer edge with `Ctrl` held alone before triggering a host switch. |
| `cooldownMs` | `integer` | `1500` | `>= 0` | Milliseconds after a switch during which edge triggers are ignored. |
| `nudgePx` | `integer` | `50` | `>= 0` | Pixels the cursor is moved inward from the triggered edge immediately before switching so returning to this PC later does not re-trigger. |
| `pollIntervalMs` | `integer` | `25` | `>= 10` | WinForms timer polling interval in milliseconds for cursor/key evaluation. |
| `monitorRefreshMs` | `integer` | `2000` | `>= 250` | Periodic interval in milliseconds to refresh active monitor rectangles in addition to the immediate Windows `DisplaySettingsChanged` event. |
| `postSwitchCtrlReleaseDelayMs` | `integer` | `250` | `>= 50` | Delay in milliseconds after sending the HID++ switch command before injecting a second synthetic `Ctrl` `KEYUP` event. |
| `switchRetries` | `integer` | `3` | `>= 0` | Number of post-switch verification and selective retry rounds for any device that remains connected to this PC after the initial `setCurrentHost` command. Set `0` to disable post-switch verification. |
| `switchVerifyDelayMs` | `integer` | `300` | `>= 0` | Milliseconds to wait after sending `setCurrentHost` before probing each device to verify it has disconnected from this PC. |
| `channels` | `object` | `{"1":"PC 1","2":"PC 2","3":"PC 3"}` | Keys `"1"`, `"2"`, `"3"` -> display strings | Custom labels displayed in the System Tray context menu. |

### Multi-PC Setup Example (3 PCs)

Assume Logitech channels are paired as: **Channel 1 = Right PC**, **Channel 2 = Center PC**, **Channel 3 = Left PC**.

1. Copy the repository folder to each PC.
2. On each PC, copy the matching template from `configs/` to `config.<COMPUTERNAME>.json` (or overwrite `config.json`):
   - **Right PC (Channel 1):** `configs/config.PC1_Right.json` (`"edges": { "left": 2 }`)
   - **Center PC (Channel 2):** `configs/config.PC2_Center.json` (`"edges": { "left": 3, "right": 1 }`)
   - **Left PC (Channel 3):** `configs/config.PC3_Left.json` (`"edges": { "right": 2 }`)
3. For a **2-PC setup** (e.g., Channel 1 on the left, Channel 2 on the right):
   - Left PC: `"edges": { "right": 2 }`
   - Right PC: `"edges": { "left": 1 }`

---

## How It Works

1. **Per-Monitor DPI Awareness v2:** Calls `SetProcessDpiAwarenessContext(-4)` (`DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2`, fallback `SetProcessDPIAware()`) so `GetCursorPos` and `EnumDisplayMonitors` operate in identical physical pixel coordinates across mixed display scaling (e.g., 125% laptop panel + 100% external displays).
2. **Automatic Display Topology Tracking:** Subscribes to Windows `Microsoft.Win32.SystemEvents.DisplaySettingsChanged` and refreshes active monitor rectangles periodically (`monitorRefreshMs`). Adding, removing, or rearranging displays in Windows updates outer boundaries automatically without restarting the application.
3. **Outer-Edge Filtering:** A switch triggers only if the cursor is within `edgeTolerancePx` of its current monitor's edge, that monitor is within `alignTolerancePx` of the global desktop extreme (`GlobalMinX`/`GlobalMaxX`/`GlobalMinY`/`GlobalMaxY`), and no other active monitor exists beyond that boundary at the cursor coordinate. Internal seams between monitors attached to the same PC never trigger a host switch.
4. **Modifier Isolation:** Requires `Ctrl` (`VK_LCONTROL` or `VK_RCONTROL`) held without `Shift`, `Alt`, `Win`, mouse buttons, or alphanumeric/function keys, preventing triggers during shortcuts such as `Ctrl+C`, `Ctrl+V`, or `Ctrl+Click` near screen edges.
5. **Stuck-`Ctrl` Prevention:** Before transmitting HID++ `setCurrentHost`, nudges the cursor inward by `nudgePx` and sends `SendInput(KEYEVENTF_KEYUP)` for both `VK_LCONTROL` and `VK_RCONTROL`. Sends a second `KEYUP` after `postSwitchCtrlReleaseDelayMs` so Windows on the source PC never retains a stuck `Ctrl` state after BLE/RF disconnection.
6. **Simultaneous Switching with Post-Switch Verification & Retry:** Resolves all matching HID++ `0x1814` endpoints first (with BLE wakeup retry if a sleeping device misses the first probe), transmits `setCurrentHost` to all devices, then waits `switchVerifyDelayMs` and probes each device via `getHostInfo`. Any device that stops responding (or reports offline on a receiver) is marked verified; any device still answering on the local host receives selective retries up to `switchRetries` rounds.

---

## Usage

### Start the System Tray Application

Run `Start_Tray.bat` (or `Start_Tray.vbs`) for a silent background process with no console window:

```cmd
Start_Tray.bat
```

- **Green icon:** Active.
- **Amber icon:** Paused.
- **Double-click icon:** Toggle Pause / Resume.
- **Right-click icon:** Pause/Resume, manual switch to Channel 1 / 2 / 3, `Refresh Monitors & Config` (reloads `config.json` without restarting), and `Exit`.

A named mutex (`Local\LogiEdgeSwitch_SingleInstance`) prevents duplicate instances.

### Auto-Start on Windows Login

Register a shortcut in the current user's `Startup` folder (no administrator rights required):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Startup.ps1
```

Remove the startup shortcut:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Startup.ps1 -Remove
```

### Diagnostics

Verify detected physical monitor bounds, configured edges, and connected Logitech HID++ 2.0 devices (including resolved `0x1814` feature indices and current channel):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Get-LogiDiagnostics.ps1
```

### One-Shot CLI Switching

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Switch-LogiHost.ps1 -Channel 1 -ReleaseCtrl
```

Or use `Switch_PC1.bat`, `Switch_PC2.bat`, `Switch_PC3.bat`.

### Running Automated Tests

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Test-LogiEdgeSwitch.ps1
```

---

## Troubleshooting

- **Tray icon is not visible on Windows 11:** Newly launched tray icons appear inside the `^` (*Show hidden icons*) overflow menu next to the system clock. Drag the green icon onto the taskbar to keep it permanently visible.
- **No Logitech devices detected in `Get-LogiDiagnostics.ps1`:**
  - Confirm the keyboard/mouse is currently switched to the PC where you are running diagnostics (HID++ commands can only reach devices currently connected to that host).
  - Verify `transport` in `config.json` is `"auto"` (or matches `"ble"` / `"receiver"`).
  - If using `productIds`, leave it empty (`[]`) to verify auto-discovery first.
- **Enable runtime logging:** Launch directly with `-EnableLog` to write timestamped switch and display-change events to `edge_switch.log`:

```powershell
powershell.exe -WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File .\Start-LogiEdgeSwitch.ps1 -EnableLog
```
