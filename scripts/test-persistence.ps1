# Does kinoz remember what it should across real restarts? Starts the real program as separate processes (silent, off-screen, with a
# throwaway data folder, your own settings are never touched) and checks the saved state and the "[mute]" trace in the log.
#   .\scripts\test-persistence.ps1 -Exe dist\app\kinoz.exe -Clip some.mp4
# Works with PowerShell 5.1 on Windows and with pwsh on Linux and macOS.
param([string]$Exe = "dist\app\kinoz.exe", [string]$Clip = "", [int]$StartWaitSec = 6)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
if (-not [IO.Path]::IsPathRooted($Exe)) { $Exe = Join-Path $Root $Exe }
if (-not $Clip) { throw "give a media file with -Clip" }
$data = Join-Path ([IO.Path]::GetTempPath()) ("kinoz-persist-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $data | Out-Null
$env:KINOZ_SILENT = '1'; $env:KINOZ_OFFSCREEN = '1'; $env:KINOZ_DATA_DIR = $data
$fails = New-Object System.Collections.ArrayList
function Check($ok, $what) { if ($ok) { "  ok   $what" } else { "  FAIL $what"; [void]$fails.Add($what) } }
function Settings() { $p = Join-Path $data 'settings.json'; if (Test-Path $p) { Get-Content $p -Raw | ConvertFrom-Json } else { [pscustomobject]@{} } }
function Prop($o, $n) { if ($o.PSObject.Properties.Name -contains $n) { $o.$n } else { $null } }
function Send($action) { & $Exe "--action=$action" | Out-Null; Start-Sleep -Milliseconds 700 }
function Start-Kinoz() { $p = Start-Process -FilePath $Exe -ArgumentList @("`"$Clip`"") -PassThru; Start-Sleep -Seconds $StartWaitSec; return $p }
function Quit-Kinoz($p) { Send 'quit'; if (-not $p.WaitForExit(15000)) { $p.Kill(); $p.WaitForExit() } }
function LogText() { $p = Join-Path $data 'logs/app.log'; if (Test-Path $p) { Get-Content $p -Raw } else { '' } }
try {
    "flow 1: mute, close normally, open again"
    $a = Start-Kinoz
    Send 'mute'
    Check ((Prop (Settings) 'muted') -eq $true) "the mute is on disk a moment after pressing M (not only at close)"
    Quit-Kinoz $a
    Check ((Prop (Settings) 'muted') -eq $true) "it is still saved after a normal close"
    $b = Start-Kinoz
    Check ((LogText) -match 'check after the first file loaded: saved=muted, engine=muted') "the second start plays muted ([mute] trace in the log)"
    "flow 2: unmute, then the process is ended abruptly"
    Send 'mute'
    Check ($null -eq (Prop (Settings) 'muted')) "unmuting is on disk at once"
    Send 'mute'
    $b.Kill(); $b.WaitForExit()                      # no clean exit: a crash, Task Manager, a power cut
    Check ((Prop (Settings) 'muted') -eq $true) "a mute survives the process being killed right after"
    "flow 3: Clean identity on close still keeps the mute"
    $s = Settings
    $o = @{}; foreach ($n in $s.PSObject.Properties.Name) { $o[$n] = $s.$n }
    $o['forgetOnExit'] = $true
    [IO.File]::WriteAllText((Join-Path $data 'settings.json'), ($o | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
    $c = Start-Kinoz
    Check ((LogText) -match 'check after the first file loaded: saved=muted, engine=muted') "it starts muted even with Clean identity on close"
    Quit-Kinoz $c
    Check ((Prop (Settings) 'muted') -eq $true) "the mute is still saved after a close that cleans the history"
    "flow 4: press M three times quickly and close at once, several times over"
    foreach ($round in 1..3) {
        $d = Start-Kinoz
        & $Exe "--action=mute" | Out-Null; Start-Sleep -Milliseconds 120          # was muted: now sound
        & $Exe "--action=mute" | Out-Null; Start-Sleep -Milliseconds 120          # muted
        & $Exe "--action=mute" | Out-Null; Start-Sleep -Milliseconds 120          # sound
        & $Exe "--action=mute" | Out-Null                                         # muted: the state left behind
        Quit-Kinoz $d
        Check ((Prop (Settings) 'muted') -eq $true) "round ${round}: left muted, so it is saved as muted"
    }
    $e = Start-Kinoz
    Check (([regex]::Matches((LogText), 'check after the first file loaded: saved=muted, engine=muted')).Count -ge 1 -and (LogText) -notmatch 'saved mute was not in effect') "the next start is muted from the first moment, with nothing to repair"
    Quit-Kinoz $e
}
finally {
    Get-Process -Name kinoz -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe } | ForEach-Object { try { $_.Kill() } catch {} }
    Start-Sleep -Milliseconds 500
    Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
}
""
if ($fails.Count) { "FAILED: $($fails.Count) check(s)"; exit 1 }
"persistence test: all checks passed"
