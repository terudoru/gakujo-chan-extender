; Inno Setup script for the Flutter Windows release bundle.
; Build the bundle first:
;   flutter build windows --release
;
; Then compile this file with Inno Setup on Windows.

#ifndef MyAppId
#define MyAppId "{{30C656ED-D1B4-4FDD-A731-43851D4EB506}"
#endif

#ifndef MyAppRegistryId
#define MyAppRegistryId "{30C656ED-D1B4-4FDD-A731-43851D4EB506}"
#endif

#define MyAppName "More Better Gakujo"

#ifndef MyAppVersion
#error MyAppVersion must be supplied by the packaging script or /DMyAppVersion.
#endif

#ifndef MyAppVersionInfo
#error MyAppVersionInfo must be supplied by the packaging script or /DMyAppVersionInfo.
#endif

#define MyAppPublisher "net.yoshida"
#define MyAppExeName "morebettergakujo_flutter.exe"

#ifndef MyBuildDir
#define MyBuildDir "..\..\build\windows\x64\runner\Release"
#endif

#ifndef MyOutputDir
#define MyOutputDir "..\..\dist\windows"
#endif

#ifndef MyOutputBaseFilename
#define MyOutputBaseFilename "MoreBetterGakujo-v" + MyAppVersion
#endif

[Setup]
#ifdef InstallerTestMode
AppId={{89144F42-FA57-47AA-A155-3046DF8F26B7}
#else
AppId={#MyAppId}
#endif
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir={#MyOutputDir}
OutputBaseFilename={#MyOutputBaseFilename}
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
#ifdef InstallerTestMode
PrivilegesRequired=lowest
CreateUninstallRegKey=no
#else
PrivilegesRequired=admin
#endif
UninstallDisplayIcon={app}\{#MyAppExeName}
CloseApplications=yes
CloseApplicationsFilter={#MyAppExeName}
RestartIfNeededByRun=no
VersionInfoVersion={#MyAppVersionInfo}

[Languages]
Name: "japanese"; MessagesFile: "compiler:Languages\Japanese.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Debug builds from older releases can leave these behind during an upgrade.
; Files present in the new build are copied back by the [Files] section.
Type: files; Name: "{app}\morebettergakujo_flutter.pdb"; Check: CanRemoveLegacy('morebettergakujo_flutter.pdb')
Type: files; Name: "{app}\data\flutter_assets\kernel_blob.bin"; Check: CanRemoveLegacy('data\flutter_assets\kernel_blob.bin')

[UninstallDelete]
Type: files; Name: "{app}\.mbg-installed-files.txt"
Type: files; Name: "{app}\.mbg-installed-files.txt.tmp"

[Files]
Source: "{#MyBuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs uninsrestartdelete; BeforeInstall: MoveLockedFile; AfterInstall: RecordInstalledFile

#ifndef InstallerTestMode
[Registry]
Root: HKCU; Subkey: "Software\Yoshida\MoreBetterGakujo"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Yoshida"; Flags: uninsdeletekeyifempty
Root: HKA; Subkey: "Software\Classes\AppUserModelId\Yoshida.MoreBetterGakujo"; ValueType: string; ValueName: "DisplayName"; ValueData: "More Better Gakujo"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\morebettergakujo"; ValueType: string; ValueName: ""; ValueData: "URL:More Better Gakujo"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\morebettergakujo"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\morebettergakujo\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; AppUserModelID: "Yoshida.MoreBetterGakujo"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

#endif

[Run]
#ifndef InstallerTestMode
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
#endif
Filename: "{app}\{#MyAppExeName}"; Flags: nowait runasoriginaluser skipifnotsilent; Check: RelaunchAfterUpdate

[Code]
const
  ManifestName = '.mbg-installed-files.txt';
  ReparsePoint = $400;
  DirectoryAttribute = $10;
  InvalidAttributes = $FFFFFFFF;
  LockedMarker = '.mbg-locked-';
  ShareRead = 1;
  OpenExisting = 3;
  ReadAttributes = $80;
  GenericRead = $80000000;
  OpenReparsePoint = $00200000;
  BackupSemantics = $02000000;
  EventModifyState = 2;
  SynchronizeAccess = $00100000;
  AccessDenied = 5;
  UpdateEventPrefix = 'Local\Yoshida.MoreBetterGakujo.Update.';
#ifdef InstallerTestMode
  InstanceMutex = 'Local\Yoshida.MoreBetterGakujo.Instance.InstallerTest';
#else
  InstanceMutex = 'Local\Yoshida.MoreBetterGakujo.Instance';
#endif

var
  PreviousFiles, CurrentFiles: TArrayOfString;
  TrackingOK, RemoveOldFiles: Boolean;
  PromptedInstallRoot: String;
  LockedCounter: Integer;
  UpdateRelaunch: Boolean;
  UpdateSource, UpdateSourceDir: LongWord;

function GetFileAttributesW(Name: String): LongWord;
  external 'GetFileAttributesW@kernel32.dll stdcall';
function MoveFileExW(ExistingName, NewName: String; Flags: LongWord): Boolean;
  external 'MoveFileExW@kernel32.dll stdcall';
function MoveFileExDelete(ExistingName: String; NewName, Flags: LongWord): Boolean;
  external 'MoveFileExW@kernel32.dll stdcall';
function CreateFileW(Name: String; Access, Share: LongWord; Security: LongWord;
  Creation, Flags: LongWord; Template: LongWord): LongWord;
  external 'CreateFileW@kernel32.dll stdcall';
function CloseHandle(Handle: LongWord): Boolean;
  external 'CloseHandle@kernel32.dll stdcall';
function OpenEventW(Access: LongWord; Inherit: Boolean; Name: String): LongWord;
  external 'OpenEventW@kernel32.dll stdcall';
function SetEvent(Handle: LongWord): Boolean;
  external 'SetEvent@kernel32.dll stdcall';
function OpenMutexW(Access: LongWord; Inherit: Boolean; Name: String): LongWord;
  external 'OpenMutexW@kernel32.dll stdcall';

function RelaunchAfterUpdate: Boolean;
begin
  Result := UpdateRelaunch;
end;

function SignalAppUpdate(const Name: String): Boolean;
var I: Integer; Event: LongWord; Source: String;
begin
  Result := False;
  if (Length(Name) <> Length(UpdateEventPrefix) + 32) or
     (Copy(Name, 1, Length(UpdateEventPrefix)) <> UpdateEventPrefix) then exit;
  for I := Length(UpdateEventPrefix) + 1 to Length(Name) do
    if Pos(Name[I], '0123456789abcdef') = 0 then exit;

  Event := OpenEventW(EventModifyState, False, Name);
  if Event = 0 then exit;
  try
    { Keep the verified source pinned while Setup reads the payload, including
      after the old application exits and releases its handles. }
    Source := ExpandConstant('{srcexe}');
    UpdateSourceDir := CreateFileW(ExtractFileDir(Source), ReadAttributes,
      ShareRead, 0, OpenExisting, BackupSemantics or OpenReparsePoint, 0);
    if UpdateSourceDir = InvalidAttributes then exit;
    UpdateSource := CreateFileW(Source, GenericRead, ShareRead, 0,
      OpenExisting, OpenReparsePoint, 0);
    if UpdateSource = InvalidAttributes then exit;
    Result := SetEvent(Event);
  finally
    CloseHandle(Event);
  end;
end;

function UpdateAppIsRunning: Boolean;
var Mutex: LongWord;
begin
  Mutex := OpenMutexW(SynchronizeAccess, False, InstanceMutex);
  if Mutex <> 0 then begin
    CloseHandle(Mutex);
    Result := True;
  end else
    { A different administrator account may lack access to the mutex. }
    Result := DLLGetLastError = AccessDenied;
end;

function TrustedRoot: Boolean;
var Root, Expected: String;
begin
  Root := RemoveBackslashUnlessRoot(ExpandFileName(ExpandConstant('{app}')));
#ifdef InstallerTestMode
  Expected := RemoveBackslashUnlessRoot(ExpandFileName('{#InstallerTestRoot}'));
#else
  Expected := RemoveBackslashUnlessRoot(ExpandFileName(ExpandConstant('{autopf}\{#MyAppName}')));
#endif
  Result := CompareText(Root, Expected) = 0;
end;

function SafeFile(RelativeName: String): Boolean;
var Root, Part, Tail, Current: String; P: Integer; Attr: LongWord;
begin
  Result := False;
  if not TrustedRoot then exit;
  if RelativeName = '' then exit;
  if (RelativeName[1] = '\') or (Pos('/', RelativeName) > 0) or (Pos(':', RelativeName) > 0) or
     (Pos('|', RelativeName) > 0) or (Pos('\\', RelativeName) > 0) or
     (Pos('\..\', '\' + RelativeName + '\') > 0) or
     (Pos('\.\', '\' + RelativeName + '\') > 0) then exit;
  Root := RemoveBackslashUnlessRoot(ExpandFileName(ExpandConstant('{app}')));
  Current := Root;
  Attr := GetFileAttributesW(Current);
  if (Attr = InvalidAttributes) or ((Attr and ReparsePoint) <> 0) then exit;
  Tail := RelativeName;
  while True do begin
    P := Pos('\', Tail);
    if P = 0 then Part := Tail else Part := Copy(Tail, 1, P - 1);
    if Part = '' then exit;
    if (Part[Length(Part)] = '.') or (Part[Length(Part)] = ' ') then exit;
    Current := Current + '\' + Part;
    Attr := GetFileAttributesW(Current);
    if (Attr = InvalidAttributes) or ((Attr and ReparsePoint) <> 0) then exit;
    if P = 0 then begin
      Result := (Attr and DirectoryAttribute) = 0;
      exit;
    end;
    if (Attr and DirectoryAttribute) = 0 then exit;
    Delete(Tail, 1, P);
  end;
end;

procedure ScheduleLockedDelete(const FullName: String);
begin
  if not MoveFileExDelete(FullName, 0, 4) then
    Log('Could not schedule locked file for deletion at reboot: ' + FullName);
end;

procedure MoveLockedFile;
var Root, FullName, RelativeName, Aside: String; Handle: LongWord; ErrorCode: Integer;
begin
  if not TrustedRoot then exit;
  Root := AddBackslash(RemoveBackslashUnlessRoot(ExpandFileName(ExpandConstant('{app}'))));
  FullName := ExpandFileName(ExpandConstant(CurrentFilename));
  if CompareText(Copy(FullName, 1, Length(Root)), Root) <> 0 then exit;
  RelativeName := Copy(FullName, Length(Root) + 1, MaxInt);
  if not SafeFile(RelativeName) then exit;
  Handle := CreateFileW(FullName, $40000000, 7, 0, 3, 0, 0);
  if Handle <> InvalidAttributes then begin
    CloseHandle(Handle);
    exit;
  end;
  ErrorCode := DLLGetLastError;
  if (ErrorCode <> 5) and (ErrorCode <> 32) then exit;
  repeat
    LockedCounter := LockedCounter + 1;
    Aside := FullName + LockedMarker + GetDateTimeString('yyyymmddhhnnss', '-', '-') + '-' + IntToStr(LockedCounter);
  until GetFileAttributesW(Aside) = InvalidAttributes;
  if MoveFileExW(FullName, Aside, 0) then begin
    Log('Moved locked file aside: ' + Aside);
    ScheduleLockedDelete(Aside);
  end else
    Log('Could not move locked file aside: ' + FullName);
end;

procedure SweepLockedFiles(const RelativeDir: String; ScheduleFailures: Boolean);
var Root, Dir, RelativeName, FullName: String; FindRec: TFindRec; Attr: LongWord;
begin
  if not TrustedRoot then exit;
  Root := RemoveBackslashUnlessRoot(ExpandFileName(ExpandConstant('{app}')));
  Dir := Root;
  if RelativeDir <> '' then Dir := AddBackslash(Root) + RelativeDir;
  Attr := GetFileAttributesW(Dir);
  if (Attr = InvalidAttributes) or ((Attr and ReparsePoint) <> 0) or
     ((Attr and DirectoryAttribute) = 0) then exit;
  if FindFirst(AddBackslash(Dir) + '*', FindRec) then begin
    try
      repeat
        if (FindRec.Name = '.') or (FindRec.Name = '..') then continue;
        RelativeName := FindRec.Name;
        if RelativeDir <> '' then RelativeName := RelativeDir + '\' + RelativeName;
        FullName := AddBackslash(Root) + RelativeName;
        Attr := GetFileAttributesW(FullName);
        if (Attr = InvalidAttributes) or ((Attr and ReparsePoint) <> 0) then continue;
        if (Attr and DirectoryAttribute) <> 0 then
          SweepLockedFiles(RelativeName, ScheduleFailures)
        else if (Pos(LockedMarker, Lowercase(FindRec.Name)) > 0) and SafeFile(RelativeName) then begin
          if not DeleteFile(FullName) then begin
            Log('Could not remove locked file: ' + FullName);
            if ScheduleFailures then ScheduleLockedDelete(FullName);
          end else
            Log('Removed locked file: ' + FullName);
        end;
      until not FindNext(FindRec);
    finally
      FindClose(FindRec);
    end;
  end;
end;

function CanRemoveLegacy(RelativeName: String): Boolean;
begin
  Result := RemoveOldFiles and SafeFile(RelativeName);
end;

function ExistingInstall(Root: String): Boolean;
var RootAttr, FileAttr: LongWord;
begin
  Root := ExpandFileName(Root);
  RootAttr := GetFileAttributesW(Root);
  FileAttr := GetFileAttributesW(AddBackslash(Root) + '{#MyAppExeName}');
  Result := (RootAttr <> InvalidAttributes) and ((RootAttr and ReparsePoint) = 0) and
    ((RootAttr and DirectoryAttribute) <> 0) and (FileAttr <> InvalidAttributes) and
    ((FileAttr and ReparsePoint) = 0) and ((FileAttr and DirectoryAttribute) = 0);
end;

procedure AskAboutOldFiles(Root: String);
begin
  if WizardSilent or not ExistingInstall(Root) then exit;
  PromptedInstallRoot := ExpandFileName(Root);
  RemoveOldFiles := MsgBox(
    '旧バージョンが見つかりました。不要になった旧バージョンのファイルを削除して更新しますか？' + #13#10 + #13#10 +
    '「いいえ」でも上書き更新します。ユーザーが変更したファイルは削除しません。',
    mbConfirmation, MB_YESNO) = IDYES;
end;

function InitializeSetup: Boolean;
var UpdateEvent: String; I: Integer;
begin
  Result := True;
  RemoveOldFiles := True;
  UpdateEvent := ExpandConstant('{param:MBGUPDATE|}');
  if WizardSilent and (UpdateEvent <> '') then begin
#ifdef InstallerTestMode
    if IsAdmin then begin
#else
    { Inno 6 adds /SPAWNWND when it elevates itself. Without the original
      process, runasoriginaluser would fall back to the elevated token. }
    if not IsAdmin or (Pos(' /SPAWNWND=$', Uppercase(GetCmdTail)) = 0) then begin
#endif
      Log('In-app update requires the original unelevated Setup process.');
      Result := False;
      exit;
    end;
    UpdateRelaunch := SignalAppUpdate(UpdateEvent);
    if not UpdateRelaunch then begin
      Log('Failed to acknowledge the in-app update.');
      Result := False;
      exit;
    end;
    { Restart Manager and the locked-file fallback still apply if exit is slow. }
    for I := 1 to 150 do begin
      if not UpdateAppIsRunning then break;
      Sleep(100);
    end;
  end;
#ifdef InstallerTestMode
  AskAboutOldFiles('{#InstallerTestRoot}');
#else
  AskAboutOldFiles(ExpandConstant('{autopf}\{#MyAppName}'));
#endif
end;

procedure DeinitializeSetup;
begin
  if (UpdateSource <> 0) and (UpdateSource <> InvalidAttributes) then
    CloseHandle(UpdateSource);
  if (UpdateSourceDir <> 0) and (UpdateSourceDir <> InvalidAttributes) then
    CloseHandle(UpdateSourceDir);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var Root: String;
begin
  Result := '';
  Root := ExpandFileName(ExpandConstant('{app}'));
  if CompareText(Root, PromptedInstallRoot) <> 0 then
    AskAboutOldFiles(Root);
end;

function RecordedPath(const Entry: String): String;
begin
  Result := '';
  if Length(Entry) > 65 then
    if Entry[65] = '|' then Result := Copy(Entry, 66, MaxInt);
end;

function IsCurrent(const RelativeName: String): Boolean;
var I: Integer;
begin
  Result := False;
  for I := 0 to GetArrayLength(CurrentFiles) - 1 do
    if CompareText(RecordedPath(CurrentFiles[I]), RelativeName) = 0 then begin
      Result := True;
      exit;
    end;
end;

procedure AddCurrent(const Entry: String);
var N: Integer;
begin
  N := GetArrayLength(CurrentFiles);
  SetArrayLength(CurrentFiles, N + 1);
  CurrentFiles[N] := Entry;
end;

procedure RecordInstalledFile;
var Root, FullName, RelativeName: String;
begin
  if not TrustedRoot then exit;
  Root := AddBackslash(RemoveBackslashUnlessRoot(ExpandFileName(ExpandConstant('{app}'))));
  FullName := ExpandFileName(ExpandConstant(CurrentFilename));
  if CompareText(Copy(FullName, 1, Length(Root)), Root) <> 0 then begin
    TrackingOK := False;
    exit;
  end;
  RelativeName := Copy(FullName, Length(Root) + 1, MaxInt);
  if not SafeFile(RelativeName) then begin
    TrackingOK := False;
    exit;
  end;
  try
    AddCurrent(GetSHA256OfFile(FullName) + '|' + RelativeName);
  except
    TrackingOK := False;
    Log('Could not record installed file: ' + RelativeName);
  end;
end;

procedure RemoveEmptyParents(const FullName: String);
var Root, Parent: String;
begin
  Root := RemoveBackslashUnlessRoot(ExpandFileName(ExpandConstant('{app}')));
  Parent := ExtractFileDir(FullName);
  while (CompareText(Parent, Root) <> 0) and
        (CompareText(Copy(Parent, 1, Length(Root) + 1), Root + '\') = 0) do begin
    if not RemoveDir(Parent) then exit;
    Parent := ExtractFileDir(Parent);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var I: Integer; RelativeName, FullName, Manifest, Temporary: String;
begin
  if CurStep = ssInstall then begin
    SweepLockedFiles('', False);
    TrackingOK := True;
    SetArrayLength(PreviousFiles, 0);
    SetArrayLength(CurrentFiles, 0);
    if SafeFile(ManifestName) then
      if not LoadStringsFromFile(ExpandConstant('{app}\') + ManifestName, PreviousFiles) then
        TrackingOK := False;
  end;
  if (CurStep <> ssPostInstall) or not TrustedRoot or not TrackingOK then exit;
  for I := 0 to GetArrayLength(PreviousFiles) - 1 do begin
    RelativeName := RecordedPath(PreviousFiles[I]);
    if (RelativeName <> '') and not IsCurrent(RelativeName) and SafeFile(RelativeName) then begin
      if not RemoveOldFiles then begin
        AddCurrent(PreviousFiles[I]);
        continue;
      end;
      FullName := AddBackslash(ExpandConstant('{app}')) + RelativeName;
      try
        if CompareText(GetSHA256OfFile(FullName), Copy(PreviousFiles[I], 1, 64)) = 0 then begin
          if DeleteFile(FullName) then
            RemoveEmptyParents(FullName)
          else begin
            Log('Could not remove obsolete installed file: ' + RelativeName);
            AddCurrent(PreviousFiles[I]);
          end;
        end else
          Log('Preserved changed file: ' + RelativeName);
      except
        Log('Could not inspect obsolete installed file: ' + RelativeName);
        AddCurrent(PreviousFiles[I]);
      end;
    end;
  end;
  Manifest := AddBackslash(ExpandConstant('{app}')) + ManifestName;
  Temporary := Manifest + '.tmp';
  if SaveStringsToUTF8File(Temporary, CurrentFiles, False) then begin
    if not MoveFileExW(Temporary, Manifest, 9) then
      Log('Could not replace installed-file manifest.');
  end else
    Log('Could not write installed-file manifest.');
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    SweepLockedFiles('', True);
end;
