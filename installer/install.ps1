# Per-user MCAST Windows installer (preserves CNG identity key on upgrade).
param(
    [string]$SourceDir = $(
        if (Test-Path (Join-Path $PSScriptRoot 'mcast_pc.exe')) {
            $PSScriptRoot
        } else {
            Join-Path (Split-Path -Parent $PSScriptRoot) 'artifacts\windows'
        }
    )
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path (Join-Path $SourceDir 'mcast_pc.exe'))) {
    throw "未找到构建产物: $SourceDir\mcast_pc.exe"
}

$installDir = Join-Path $env:LOCALAPPDATA 'Programs\MCAST'
$exePath = Join-Path $installDir 'mcast_pc.exe'
$uninstallScript = Join-Path $installDir 'uninstall.ps1'

New-Item -ItemType Directory -Force -Path $installDir | Out-Null
Get-Process mcast_pc -ErrorAction SilentlyContinue | Stop-Process -Force

Get-ChildItem -Path $SourceDir -Force | Where-Object { $_.Name -ne 'install.ps1' } | ForEach-Object {
    Copy-Item -Recurse -Force $_.FullName $installDir
}
Copy-Item -Force (Join-Path $PSScriptRoot 'uninstall.ps1') $uninstallScript

# Start Menu shortcut
$startMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$shortcutPath = Join-Path $startMenu 'MCAST.lnk'
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $exePath
$shortcut.WorkingDirectory = $installDir
$shortcut.Description = 'MCAST 无线投屏与操控'
$shortcut.Save()

# Add/Remove Programs (HKCU per-user entry)
$regKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MCAST'
New-Item -Path $regKey -Force | Out-Null
Set-ItemProperty -Path $regKey -Name 'DisplayName' -Value 'MCAST'
Set-ItemProperty -Path $regKey -Name 'DisplayVersion' -Value '0.3.4'
Set-ItemProperty -Path $regKey -Name 'Publisher' -Value 'MCAST'
Set-ItemProperty -Path $regKey -Name 'InstallLocation' -Value $installDir
Set-ItemProperty -Path $regKey -Name 'DisplayIcon' -Value $exePath
Set-ItemProperty -Path $regKey -Name 'UninstallString' -Value "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$uninstallScript`""
Set-ItemProperty -Path $regKey -Name 'NoModify' -Value 1 -Type DWord
Set-ItemProperty -Path $regKey -Name 'NoRepair' -Value 1 -Type DWord

Write-Host "MCAST 已安装至: $installDir"
