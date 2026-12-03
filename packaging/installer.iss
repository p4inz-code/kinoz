; kinoz Setup.exe — a thin single-file wrapper. It never shows an Inno wizard: it unpacks the app to a temp folder
; and starts kinoz's OWN setup window (kinoz.exe --installer), which is drawn by the app itself.
; Options for scripts (all optional):  /SILENT  /DIR="D:\Programs\kinoz"  /NOLAUNCH=1  /DESKTOP=1  /NORIGHTCLICK=1  /NOOPENWITH=1  /ALLOWDOWNGRADE=1  (tests only: /TESTROOT=name)
; Exit code: 0 done, 1 failed, 2 another setup is running, 3 a newer kinoz is already installed, 5 could not unpack.
;   Build: scripts\release.ps1   (creates dist\payload.zip first, see scripts\make-payload.ps1)
#define AppName "kinoz"
#define AppVer "0.5.0"

[Setup]
AppId={{B3E1D3A8-5C2F-4F1E-9B6A-7D2C4E8A1F90}
AppName={#AppName}
AppVersion={#AppVer}
AppPublisher=P4inz Interactive Labs
AppPublisherURL=https://github.com/p4inz-code/kinoz
AppCopyright=Copyright (C) 2026 Atharva Patil. Free software under the GNU GPL v3.
VersionInfoVersion={#AppVer}
CreateAppDir=no
Uninstallable=no
DisableStartupPrompt=yes
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
DisableWelcomePage=yes
DisableFinishedPage=yes
OutputDir=..\dist\installer
OutputBaseFilename=kinoz-Setup-{#AppVer}
SetupIconFile=..\resources\app.ico
Compression=none
SolidCompression=no
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Files]
Source: "..\dist\payload.zip"; DestDir: "{tmp}"; Flags: dontcopy

[Code]
// Returning False from InitializeSetup ends Inno without ever showing its own screens. To hand kinoz's own exit code back to
// whoever started Setup (a script, the in-app updater), the process ends with that code once the temp files are gone.
procedure ExitProcess(uExitCode: Cardinal); external 'ExitProcess@kernel32.dll stdcall';

// Ends the process with kinoz's exit code. Inno's own temp folder is still in use by this process, so a tiny detached command
// removes it a moment after we are gone.
procedure Finish(Code: Cardinal);
var
  Rc: Integer;
begin
  Exec(ExpandConstant('{sys}\cmd.exe'), '/c ping -n 3 127.0.0.1 >nul & rmdir /s /q "' + ExpandConstant('{tmp}') + '"', '', SW_HIDE, ewNoWait, Rc);
  ExitProcess(Code);
end;

function Unpack(const Zip, Dir: String): Boolean;
var
  Rc: Integer;
begin
  Result := Exec(ExpandConstant('{sys}\tar.exe'), '-xf "' + Zip + '" -C "' + Dir + '"', '', SW_HIDE, ewWaitUntilTerminated, Rc) and (Rc = 0);
  if not Result then                      // very old Windows 10 builds have no tar.exe: PowerShell can unzip too
    Result := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      '-NoProfile -NonInteractive -Command "Expand-Archive -LiteralPath ''' + Zip + ''' -DestinationPath ''' + Dir + ''' -Force"',
      '', SW_HIDE, ewWaitUntilTerminated, Rc) and (Rc = 0);
  if Result then Result := FileExists(Dir + '\kinoz.exe') and FileExists(Dir + '\manifest.json');
end;

function BuildArgs(): String;
var
  D: String;
begin
  Result := '--installer';
  if WizardSilent then Result := Result + ' --silent';          // updates run silently, no window
  D := ExpandConstant('{param:DIR|}');                           // /DIR="D:\Programs\kinoz"
  if D <> '' then Result := Result + ' --dest "' + D + '"';
  if CompareText(ExpandConstant('{param:NOLAUNCH|0}'), '1') = 0 then Result := Result + ' --no-launch';
  if CompareText(ExpandConstant('{param:DESKTOP|0}'), '1') = 0 then Result := Result + ' --desktop';
  if CompareText(ExpandConstant('{param:NORIGHTCLICK|0}'), '1') = 0 then Result := Result + ' --no-rightclick';
  if CompareText(ExpandConstant('{param:NOOPENWITH|0}'), '1') = 0 then Result := Result + ' --no-openwith';
  if CompareText(ExpandConstant('{param:ALLOWDOWNGRADE|0}'), '1') = 0 then Result := Result + ' --allow-downgrade';
  D := ExpandConstant('{param:TESTROOT|}');                      // for the automatic tests: keeps every change away from the real registry
  if D <> '' then Result := Result + ' --test-root "' + D + '"';
end;

function InitializeSetup(): Boolean;
var
  Rc: Integer;
  Dir, Zip: String;
begin
  Result := False;
  Rc := 0;
  ExtractTemporaryFile('payload.zip');
  Zip := ExpandConstant('{tmp}\payload.zip');
  Dir := ExpandConstant('{tmp}\kinoz-setup');
  DelTree(Dir, True, True, True);                                  // never mix with an earlier, interrupted unpack
  ForceDirectories(Dir);
  if not Unpack(Zip, Dir) then
  begin
    if not WizardSilent then MsgBox('kinoz could not unpack its setup files. Your PC was not changed.', mbError, MB_OK);
    DelTree(Dir, True, True, True);
    Finish(5);
  end;
  if not Exec(Dir + '\kinoz.exe', BuildArgs(), Dir, SW_SHOW, ewWaitUntilTerminated, Rc) then
  begin
    if not WizardSilent then MsgBox('kinoz setup could not start. Your PC was not changed.', mbError, MB_OK);
    Rc := 6;
  end;
  DelTree(Dir, True, True, True);
  DeleteFile(Zip);
  Finish(Rc);
end;
