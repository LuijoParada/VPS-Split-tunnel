# Run once as Administrator to launch VPN-Control.exe without UAC prompts.
$exePath = Join-Path $PSScriptRoot "VPN-Control.exe"
$icoPath = Join-Path $PSScriptRoot "vpn.ico"
$taskName = "VPSTunnelSingBox"

if (-not (Test-Path $exePath)) {
    Write-Error "VPN-Control.exe not found. Run build.bat first."
    exit 1
}

$action = New-ScheduledTaskAction -Execute $exePath -WorkingDirectory $PSScriptRoot
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)

Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Settings $settings -Force | Out-Null

$desktop = [Environment]::GetFolderPath("Desktop")
$lnkPath = Join-Path $desktop "VPN-Control.lnk"
$wsh = New-Object -ComObject WScript.Shell
$sc = $wsh.CreateShortcut($lnkPath)
$sc.TargetPath = "C:\Windows\System32\schtasks.exe"
$sc.Arguments = "/run /tn `"$taskName`""
$sc.WorkingDirectory = $PSScriptRoot
if (Test-Path $icoPath) {
    $sc.IconLocation = "$icoPath,0"
}
$sc.WindowStyle = 7
$sc.Description = "Start VPS split-tunnel controller"
$sc.Save()

Write-Host "Registered scheduled task '$taskName' and created Desktop shortcut." -ForegroundColor Green
