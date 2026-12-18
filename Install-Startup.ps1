[CmdletBinding()]
param(
    [switch]$Remove
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$startupDir = [Environment]::GetFolderPath("Startup")
$shortcutPath = Join-Path -Path $startupDir -ChildPath "LogiEdgeSwitch.lnk"

if ($Remove) {
    if (Test-Path -LiteralPath $shortcutPath) {
        Remove-Item -LiteralPath $shortcutPath -Force
        Write-Output "Removed startup shortcut: $shortcutPath"
    }
    else {
        Write-Output "Startup shortcut does not exist: $shortcutPath"
    }
    exit 0
}

$vbsPath = Join-Path -Path $scriptDir -ChildPath "Start_Tray.vbs"
if (-not (Test-Path -LiteralPath $vbsPath)) {
    throw "Launcher not found: $vbsPath"
}

$wsh = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($shortcutPath)
$shortcut.TargetPath = "wscript.exe"
$shortcut.Arguments = ('//nologo "{0}"' -f $vbsPath)
$shortcut.WorkingDirectory = $scriptDir
$shortcut.Description = "LogiEdgeSwitch - Edge + Ctrl Logitech HID++ Host Switcher"
$shortcut.Save()

Write-Output "Created startup shortcut: $shortcutPath"
