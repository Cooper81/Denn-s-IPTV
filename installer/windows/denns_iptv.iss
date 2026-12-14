; Aufruf: ISCC.exe /DAppVersion=1.0.0 installer\windows\denns_iptv.iss
#ifndef AppVersion
  #error AppVersion fehlt (Aufruf mit /DAppVersion=X.Y.Z)
#endif

[Setup]
; Die AppId darf sich nie ändern, sonst erkennt das Setup ältere Versionen nicht.
AppId={{7C1E4E0B-5C0B-4B53-9D3D-81D0E2A1F6C4}
AppName=Denn's IPTV
AppVersion={#AppVersion}
AppPublisher=Cooper81
AppCopyright=Copyright (c) 2026 Cooper81
DefaultDirName={localappdata}\Programs\Denns IPTV
DefaultGroupName=Denn's IPTV
DisableProgramGroupPage=yes
; Installation pro Benutzer: Updates laufen ohne Administratorabfrage.
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
LicenseFile=..\..\LICENSE
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\denns_iptv.exe
OutputDir=..\..\dist
OutputBaseFilename=denns-iptv-{#AppVersion}-windows-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Denn's IPTV"; Filename: "{app}\denns_iptv.exe"
Name: "{autodesktop}\Denn's IPTV"; Filename: "{app}\denns_iptv.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\denns_iptv.exe"; Description: "{cm:LaunchProgram,Denn's IPTV}"; Flags: nowait postinstall
