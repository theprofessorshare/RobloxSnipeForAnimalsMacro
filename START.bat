@echo off
setlocal
 title AutoPress Launcher
cd /d "%~dp0"

if not exist "AutoPress.ahk" (
    echo [ERROR] AutoPress.ahk was not found in this folder.
    pause
    exit /b 1
)
if not exist "detect.png" (
    echo [ERROR] detect.png was not found in this folder.
    pause
    exit /b 1
)

if exist "AutoHotkey32.exe" (
    echo Trying AutoHotkey 32-bit first...
    start "" /b "%~dp0AutoHotkey32.exe" "%~dp0AutoPress.ahk"
    timeout /t 2 /nobreak >nul
    tasklist /FI "IMAGENAME eq AutoHotkey32.exe" 2>nul | find /I "AutoHotkey32.exe" >nul
    if not errorlevel 1 goto :started32
    echo 32-bit did not stay running. Trying 64-bit...
) else (
    echo AutoHotkey32.exe not found. Trying 64-bit...
)

if exist "AutoHotkey64.exe" (
    start "" /b "%~dp0AutoHotkey64.exe" "%~dp0AutoPress.ahk"
    timeout /t 2 /nobreak >nul
    tasklist /FI "IMAGENAME eq AutoHotkey64.exe" 2>nul | find /I "AutoHotkey64.exe" >nul
    if not errorlevel 1 goto :started64
    echo [ERROR] AutoHotkey 64-bit also failed to stay running.
) else (
    echo [ERROR] AutoHotkey64.exe was not found.
)

echo.
echo AutoPress could not be started. Check that both bundled AutoHotkey EXEs
are compatible with AutoHotkey v2 and that the script has no errors.
pause
exit /b 1

:started32
echo AutoPress started with AutoHotkey 32-bit.
exit /b 0

:started64
echo AutoPress started with AutoHotkey 64-bit.
exit /b 0
