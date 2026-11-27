; Inno Setup script for iPhone Backup.
; Built automatically by GitHub Actions (.github/workflows/release.yml) when a version tag (v1.0.0, ...) is pushed.
; To build by hand: install Inno Setup 6, then run:  iscc installer\iPhoneBackup.iss /DAppVersion=1.0.0

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#define AppName "iPhone Backup"
#define RepoUrl "https://github.com/plo-sweetP/iphone-to-pc-backup"
#define PowerShell "{sys}\WindowsPowerShell\v1.0\powershell.exe"

[Setup]
AppId={{6C1F3B2E-8E4A-4B7C-9F1D-2A5E7C3B9D41}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=plo-sweetP
AppPublisherURL={#RepoUrl}
AppSupportURL={#RepoUrl}/issues
AppUpdatesURL={#RepoUrl}/releases
; Installs for the current user only: no admin password needed.
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\iPhone Backup
DisableDirPage=yes
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=iPhoneBackupSetup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName={#AppName}
UninstallDisplayIcon={sys}\imageres.dll,42
VersionInfoVersion={#AppVersion}
VersionInfoDescription={#AppName} setup
; The app's script files aren't locked while it runs, so there's nothing to close.
CloseApplications=no

[Tasks]
Name: "desktopicon"; Description: "Create a &Desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
; Only the program files. Your settings (iphone-backup-settings.json) are never part of
; the installer, so they're kept when you install a newer version.
Source: "..\iPhone Backup.ps1";                    DestDir: "{app}"; Flags: ignoreversion
Source: "..\copy-missing-from-iphone.ps1";         DestDir: "{app}"; Flags: ignoreversion
Source: "..\verify-iphone-backup.ps1";             DestDir: "{app}"; Flags: ignoreversion
Source: "..\copy-backup-to-external-drive.ps1";    DestDir: "{app}"; Flags: ignoreversion
Source: "..\README - iPhone backup.html";          DestDir: "{app}"; Flags: ignoreversion

[INI]
; Tells the app which version is installed, so "Check for updates" can compare it with GitHub.
Filename: "{app}\version.ini"; Section: "app"; Key: "version"; String: "{#AppVersion}"; Flags: uninsdeletesection

[UninstallDelete]
Type: files; Name: "{app}\version.ini"

[Icons]
Name: "{group}\{#AppName}"; Filename: "{#PowerShell}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ""{app}\iPhone Backup.ps1"""; WorkingDir: "{app}"; \
  IconFilename: "{sys}\imageres.dll"; IconIndex: 42; Comment: "Copy iPhone photos and videos to this PC and an external drive"
Name: "{group}\{#AppName} guide"; Filename: "{app}\README - iPhone backup.html"
Name: "{autodesktop}\{#AppName}"; Filename: "{#PowerShell}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ""{app}\iPhone Backup.ps1"""; WorkingDir: "{app}"; \
  IconFilename: "{sys}\imageres.dll"; IconIndex: 42; Comment: "Copy iPhone photos and videos to this PC and an external drive"; Tasks: desktopicon

[Run]
Filename: "{#PowerShell}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ""{app}\iPhone Backup.ps1"""; WorkingDir: "{app}"; \
  Description: "Open {#AppName} now"; Flags: postinstall nowait skipifsilent runhidden
; After an update started from inside the app (setup runs with /UPDATE=1), reopen the app.
Filename: "{#PowerShell}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ""{app}\iPhone Backup.ps1"""; WorkingDir: "{app}"; \
  Flags: nowait runhidden; Check: IsAppUpdate

[Code]
// Windows needs Apple's free "Apple Devices" app (or iTunes) to see an iPhone.
// If it's missing, show a page that explains this and opens the Microsoft Store.
const
  AppleStoreLink = 'ms-windows-store://pdp/?ProductId=9NP83LWLPZ9K';
  AppleWebLink   = 'https://apps.microsoft.com/detail/9NP83LWLPZ9K';

var
  ApplePage: TOutputMsgWizardPage;

// True when the app started this setup to update itself (it passes /UPDATE=1).
function IsAppUpdate: Boolean;
begin
  Result := ExpandConstant('{param:update|0}') = '1';
end;

function AppleSoftwareInstalled: Boolean;
var
  ResultCode: Integer;
begin
  Result := True;   // if the check can't run, don't nag
  if Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      '-NoProfile -ExecutionPolicy Bypass -Command "if ((Get-AppxPackage -Name ''AppleInc.AppleDevices'') -or ' +
      '(Get-AppxPackage -Name ''AppleInc.iTunes'') -or ' +
      '(Get-Service -Name ''Apple Mobile Device Service'' -ErrorAction SilentlyContinue)) { exit 0 } else { exit 1 }"',
      '', SW_HIDE, ewWaitUntilTerminated, ResultCode) then
    Result := (ResultCode = 0);
end;

procedure OpenStoreClick(Sender: TObject);
var
  ErrorCode: Integer;
begin
  if not ShellExec('open', AppleStoreLink, '', '', SW_SHOWNORMAL, ewNoWait, ErrorCode) then
    ShellExec('open', AppleWebLink, '', '', SW_SHOWNORMAL, ewNoWait, ErrorCode);
end;

procedure InitializeWizard;
var
  StoreButton: TNewButton;
begin
  if AppleSoftwareInstalled then exit;
  ApplePage := CreateOutputMsgPage(wpWelcome,
    'One more thing: Apple Devices',
    'Windows needs a free app from Apple to see an iPhone.',
    'This PC doesn''t have Apple''s "Apple Devices" app (or iTunes). Without it, Windows can''t see the photos on an iPhone.' + #13#10#13#10 +
    'Click "Open Microsoft Store" below, then click Get. It''s free.' + #13#10#13#10 +
    'You can keep going with this setup while it installs. The iPhone Backup app will also remind you if it''s still missing.');
  StoreButton := TNewButton.Create(ApplePage);
  StoreButton.Parent := ApplePage.Surface;
  StoreButton.Caption := 'Open Microsoft Store';
  StoreButton.Left := 0;
  StoreButton.Top := ScaleY(150);
  StoreButton.Width := ScaleX(180);
  StoreButton.Height := ScaleY(30);
  StoreButton.OnClick := @OpenStoreClick;
end;
