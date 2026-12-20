; cargo-cleanup's Windows installer, built by the Release Please workflow.
; Installs the PowerShell prune script per user and registers the daily
; CargoBuildPrune scheduled task, matching windows\install.ps1.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
; A fresh AppId so this uninstall entry does not collide with any other installer.
AppId={{FC6DEBF9-9099-4747-B6E5-91ABA41B1D98}
AppName=cargo-cleanup
AppVersion={#AppVersion}
AppVerName=cargo-cleanup {#AppVersion}
AppPublisher=WentTheFox
AppPublisherURL=https://github.com/WentTheFox/cargo-cleanup
AppSupportURL=https://github.com/WentTheFox/cargo-cleanup/issues
AppUpdatesURL=https://github.com/WentTheFox/cargo-cleanup/releases
VersionInfoVersion={#AppVersion}
VersionInfoCompany=WentTheFox
VersionInfoDescription=cargo-cleanup {#AppVersion} installer
VersionInfoProductName=cargo-cleanup
DefaultDirName={localappdata}\cargo-cleanup
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible or arm64
ArchitecturesInstallIn64BitMode=x64compatible or arm64
CloseApplications=no
SourceDir=..\..
OutputDir=dist
OutputBaseFilename=cargo-cleanup-{#AppVersion}-windows-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "windows\cargo-build-prune.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "cargo-config.example.toml"; DestDir: "{app}"; Flags: ignoreversion
Source: "README.md"; DestDir: "{app}\docs"; Flags: ignoreversion
Source: "LICENSE"; DestDir: "{app}\docs"; Flags: ignoreversion
Source: "packaging\windows\installer-actions.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "packaging\windows\installer-actions.ps1"; DestDir: "{tmp}"; Flags: dontcopy

[Run]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\installer-actions.ps1"" -Action install -InstallDir ""{app}"""; StatusMsg: "Registering the daily CargoBuildPrune task..."; Flags: runhidden waituntilterminated

[UninstallRun]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\installer-actions.ps1"" -Action uninstall -InstallDir ""{app}"""; Flags: runhidden waituntilterminated; RunOnceId: "UnregisterCargoBuildPrune"

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  // Stop a running cleanup before Setup replaces the script. Harmless when there
  // is no task yet.
  ExtractTemporaryFile('installer-actions.ps1');
  Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{tmp}\installer-actions.ps1') + '" -Action stop -InstallDir "' + ExpandConstant('{app}') + '"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Result := '';
end;
