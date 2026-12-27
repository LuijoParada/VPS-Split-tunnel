@echo off
setlocal

set "SCRIPT_DIR=%~dp0"
set "SRC=%SCRIPT_DIR%VPNControl.cs"
set "OUT=%SCRIPT_DIR%VPN-Control.exe"
set "ICON=%SCRIPT_DIR%vpn.ico"
set "CSC=C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if not exist "%CSC%" (
    set "CSC=C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe"
)

if not exist "%CSC%" (
    echo [ERROR] Could not find .NET Framework csc.exe compiler.
    exit /b 1
)

if exist "%ICON%" (
    "%CSC%" /nologo /target:winexe /win32icon:"%ICON%" /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.Web.Extensions.dll /out:"%OUT%" "%SRC%"
) else (
    echo [INFO] vpn.ico not found; compiling without custom icon.
    "%CSC%" /nologo /target:winexe /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.Web.Extensions.dll /out:"%OUT%" "%SRC%"
)

if errorlevel 1 (
    echo [ERROR] Build failed.
    exit /b %errorlevel%
)

echo [INFO] Built %OUT% successfully.
exit /b 0
