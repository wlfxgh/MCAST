# Per-user MCAST Windows uninstaller: actively removes the Windows CNG identity key.
$ErrorActionPreference = 'Continue'

$installDir = Join-Path $env:LOCALAPPDATA 'Programs\MCAST'
$dataDir = Join-Path $env:LOCALAPPDATA 'MCAST'
$dllPath = Join-Path $installDir 'mcast_pc_native.dll'

Get-Process mcast_pc -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 300

if (Test-Path $dllPath) {
    try {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class McastNativeCleanup {
    [DllImport("$($dllPath.Replace('\', '\\'))", CallingConvention = CallingConvention.Cdecl)]
    [return: MarshalAs(UnmanagedType.I1)]
    public static extern bool mcast_pc_delete_identity();
}
"@
        $deleted = [McastNativeCleanup]::mcast_pc_delete_identity()
        Write-Host "CNG 身份密钥删除结果: $deleted"
    } catch {
        Write-Warning "调用 mcast_pc_delete_identity 失败: $_"
    }
}

$shortcutPath = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\MCAST.lnk'
Remove-Item -Force -ErrorAction SilentlyContinue $shortcutPath
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MCAST'
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $dataDir
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $installDir

Write-Host "MCAST 已卸载并清理用户数据与身份密钥。"
