@echo off
setlocal
powershell.exe -WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File "%~dp0Switch-LogiHost.ps1" -Channel 2 -ReleaseCtrl %*
exit /b %ERRORLEVEL%
