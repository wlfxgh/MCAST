; MCAST Windows per-user installer (Inno Setup 7)
; Preserves Windows CNG identity key on upgrade; removes it cleanly on uninstall.

#define MyAppName "MCAST"
#define MyAppVersion "0.3.5"
#define MyAppPublisher "wlfxgh"
#define MyAppURL "https://github.com/wlfxgh/MCAST"
#define MyAppExeName "mcast_pc.exe"

[Setup]
AppId={{8E92C4A1-6D3B-4B7F-9A41-7C3E8D5B2F10}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\artifacts\v{#MyAppVersion}
OutputBaseFilename=MCAST-{#MyAppVersion}-windows-x64-setup
SetupIconFile=..\pc\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
CloseApplicationsFilter={#MyAppExeName}
LicenseFile=..\LICENSE
VersionInfoVersion={#MyAppVersion}.0
VersionInfoProductName={#MyAppName}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription=MCAST Wireless Screen Casting Installer

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\pc\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README_EN.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\CHANGELOG.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\CHANGELOG_EN.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  ResultCode: Integer;
  DllPath: String;
  ScriptPath: String;
  ScriptBody: String;
begin
  if CurUninstallStep = usUninstall then
  begin
    DllPath := ExpandConstant('{app}\mcast_pc_native.dll');
    if FileExists(DllPath) then
    begin
      ScriptPath := ExpandConstant('{tmp}\mcast_clean_identity.ps1');
      ScriptBody :=
        'param([string]$p)' + #13#10 +
        'if (Test-Path $p) {' + #13#10 +
        '  $esc = $p.Replace(''\'', ''\\'')' + #13#10 +
        '  Add-Type -TypeDefinition "using System; using System.Runtime.InteropServices; public static class McastClean { [DllImport(`"$esc`", CallingConvention=CallingConvention.Cdecl)] [return: MarshalAs(UnmanagedType.I1)] public static extern bool mcast_pc_delete_identity(); }"' + #13#10 +
        '  [void][McastClean]::mcast_pc_delete_identity()' + #13#10 +
        '}' + #13#10;
      if SaveStringToFile(ScriptPath, ScriptBody, False) then
      begin
        Exec(
          ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
          '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + ScriptPath + '" "' + DllPath + '"',
          '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
        DeleteFile(ScriptPath);
      end;
    end;
    DelTree(ExpandConstant('{localappdata}\MCAST'), True, True, True);
  end;
end;
