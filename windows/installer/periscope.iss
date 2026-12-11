; Inno Setup script for Periscope's Windows installer, built by CI
; (.github/workflows/windows.yml) beside the portable zip from the same build:
; some people want a folder, others a Start Menu entry and an uninstaller.
;
; CI passes the version as /DAppVersion=X.Y.Z; the fallback is for compiling
; it by hand.
#ifndef AppVersion
  #define AppVersion "0.0.0-dev"
#endif

#define AppName "Periscope"
#define AppPublisher "Periscope"
#define AppExeName "periscope.exe"
#define ReleaseDir "..\..\build\windows\x64\runner\Release"

[Setup]
; A fixed id, so every version upgrades the same install.
AppId={{7C38778A-40DC-4987-9E60-77A8F6ED2B0F}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL=https://github.com/TraceApps/periscope
; Per user, with no admin prompt: the in-app updater (app_installer.dart)
; replaces its own folder without elevation, which Program Files would stop.
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
PrivilegesRequired=lowest
UninstallDisplayIcon={app}\{#AppExeName}
LicenseFile=..\..\LICENSE
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=Output
OutputBaseFilename=Periscope-Setup-x64
SetupIconFile=..\runner\resources\app_icon.ico
DisableProgramGroupPage=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; The whole build, so a new DLL is picked up without editing this.
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Registry]
; Offered for ssh://, vnc:// and rdp:// links as a capable app, so Windows
; asks rather than Periscope taking them over (Settings, Default Apps).
Root: HKCU; Subkey: "Software\Classes\Periscope.Url"; ValueType: string; ValueData: "Periscope link"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Periscope.Url"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Periscope.Url\DefaultIcon"; ValueType: string; ValueData: "{app}\{#AppExeName},0"
Root: HKCU; Subkey: "Software\Classes\Periscope.Url\shell\open\command"; ValueType: string; ValueData: """{app}\{#AppExeName}"" ""%1"""
Root: HKCU; Subkey: "Software\Periscope\Capabilities"; ValueType: string; ValueName: "ApplicationName"; ValueData: "{#AppName}"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Periscope\Capabilities"; ValueType: string; ValueName: "ApplicationDescription"; ValueData: "Remote desktop, VNC and SSH"
Root: HKCU; Subkey: "Software\Periscope\Capabilities\URLAssociations"; ValueType: string; ValueName: "ssh"; ValueData: "Periscope.Url"
Root: HKCU; Subkey: "Software\Periscope\Capabilities\URLAssociations"; ValueType: string; ValueName: "vnc"; ValueData: "Periscope.Url"
Root: HKCU; Subkey: "Software\Periscope\Capabilities\URLAssociations"; ValueType: string; ValueName: "rdp"; ValueData: "Periscope.Url"
; Chat notifications' name and picture, which the app registers itself
; (chat_notice.rs); gone with the app.
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\app.periscope.remote"; ValueType: string; ValueName: "DisplayName"; ValueData: "{#AppName}"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\RegisteredApplications"; ValueType: string; ValueName: "Periscope"; ValueData: "Software\Periscope\Capabilities"; Flags: uninsdeletevalue

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
