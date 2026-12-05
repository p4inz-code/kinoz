# Tests the whole setup life cycle (install, update, repair, downgrade guard, damaged setup files, locked file rollback,
# uninstall) with the real kinoz.exe, in test mode. Nothing real is touched:
#   - the registry goes under HKCU\Software\kinoz-test\<name> (never the real keys),
#   - shortcuts and the setup log go to %TEMP%\kinoz-test-<name>,
#   - the install lives in a throwaway folder,
#   - no window is shown (--silent), nothing is announced to Explorer.
# Usage:  .\scripts\test-installer.ps1 [-App dist\app] [-Work <folder>]
param([string]$App = "dist\app", [string]$Work = "", [string]$Setup = "")
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
if (-not [IO.Path]::IsPathRooted($App)) { $App = Join-Path $Root $App }
$exe = Join-Path $App 'kinoz.exe'
if (-not (Test-Path $exe)) { throw "kinoz.exe not found in $App" }
if (-not $Work) { $Work = Join-Path ([IO.Path]::GetTempPath()) ("kinoz-itest-" + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
New-Item -ItemType Directory -Force $Work | Out-Null
$name = 'itest' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$regRoot = "HKCU:\Software\kinoz-test\$name"
$testTmp = Join-Path ([IO.Path]::GetTempPath()) "kinoz-test-$name"
$uninstKey = "$regRoot\Software\Microsoft\Windows\CurrentVersion\Uninstall\kinoz"
if ($env:GITHUB_ACTIONS -eq 'true') {      # a disposable build machine: a crash must end the process at once, not wait for the error-reporting dialog
    New-Item -Path 'HKCU:\Software\Microsoft\Windows\Windows Error Reporting' -Force | Out-Null
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\Windows Error Reporting' -Name DontShowUI -Value 1 -Type DWord
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\Windows Error Reporting' -Name Disabled -Value 1 -Type DWord
    New-Item -Path 'HKCU:\Software\Microsoft\Windows\Windows Error Reporting\Consent' -Force | Out-Null
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\Windows Error Reporting' -Name DefaultConsent -Value 1 -Type DWord
}
$fails = New-Object System.Collections.ArrayList
$n = 0
function Check($ok, $what) { $script:n++; if ($ok) { "  ok   $what" } else { "  FAIL $what"; [void]$fails.Add($what) } }
function DumpEvents {
    try { Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = (Get-Date).AddMinutes(-15) } -ErrorAction Stop | Where-Object { $_.Message -match 'kinoz' } | Select-Object -First 6 | ForEach-Object { Write-Host "        event: $($_.ProviderName) $($_.Id): $(($_.Message -replace '\s+', ' ').Substring(0, [Math]::Min(500, $_.Message.Length)))" } } catch { Write-Host "        no event log: $_" }
}
# Runs a program and waits for it, but never forever: a hang is a failure with the setup log attached, not a stuck build.
function RunProc($file, $argList, [int]$limit = 60, $style = 'Hidden') {
    $env:KINOZ_BREADCRUMB = Join-Path $Work 'breadcrumb.txt'; Remove-Item $env:KINOZ_BREADCRUMB -ErrorAction SilentlyContinue
    $p = Start-Process -FilePath $file -ArgumentList $argList -PassThru -WindowStyle $style
    if (-not $p.WaitForExit($limit * 1000)) {
        Write-Host "  HANG  $(Split-Path -Leaf $file) did not finish in $limit s"
        $p.Refresh()
        Write-Host "        window title: '$($p.MainWindowTitle)', responding: $($p.Responding), cpu: $($p.TotalProcessorTime), threads: $($p.Threads.Count)"
        try { $m = @($p.Modules | ForEach-Object { $_.ModuleName }); Write-Host "        $($m.Count) modules, last: $(($m | Select-Object -Last 12) -join ', ')" } catch { Write-Host "        modules: $_" }
        # where is every thread waiting? (return addresses found on each stack, as module+offset: a poor man's call stack)
        try {
            Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class KzStack {
  [DllImport("kernel32")] static extern IntPtr OpenThread(uint a, bool i, uint id);
  [DllImport("kernel32")] static extern IntPtr OpenProcess(uint a, bool i, int pid);
  [DllImport("kernel32")] static extern uint SuspendThread(IntPtr h);
  [DllImport("kernel32")] static extern bool GetThreadContext(IntPtr h, IntPtr c);
  [DllImport("kernel32")] static extern bool ReadProcessMemory(IntPtr p, IntPtr a, byte[] b, int n, out int r);
  public static ulong[] Sample(int pid, int tid) {
    IntPtr ht = OpenThread(0x1A, false, (uint)tid), hp = OpenProcess(0x10, false, pid);
    if (ht == IntPtr.Zero || hp == IntPtr.Zero) return new ulong[0];
    SuspendThread(ht);
    IntPtr raw = Marshal.AllocHGlobal(1232 + 32); long al = (raw.ToInt64() + 15) & ~15L; IntPtr c = new IntPtr(al);
    for (int i = 0; i < 1232; i += 8) Marshal.WriteInt64(c, i, 0);
    Marshal.WriteInt32(c, 0x30, 0x100003);
    if (!GetThreadContext(ht, c)) return new ulong[0];
    ulong rip = (ulong)Marshal.ReadInt64(c, 0xF8), rsp = (ulong)Marshal.ReadInt64(c, 0x98);
    byte[] b = new byte[8192]; int n; ReadProcessMemory(hp, new IntPtr((long)rsp), b, b.Length, out n);
    ulong[] r = new ulong[1 + n / 8]; r[0] = rip; for (int i = 0; i + 8 <= n; i += 8) r[1 + i / 8] = BitConverter.ToUInt64(b, i);
    return r;
  }
}
"@
            $mods = @($p.Modules | ForEach-Object { [pscustomobject]@{ N = $_.ModuleName; B = [uint64]$_.BaseAddress.ToInt64(); S = [uint64]$_.ModuleMemorySize } })
            foreach ($t in $p.Threads) {
                $v = [KzStack]::Sample($p.Id, $t.Id); $hits = New-Object System.Collections.ArrayList
                foreach ($a in $v) { foreach ($m in $mods) { if ($a -ge $m.B -and $a -lt ($m.B + $m.S)) { [void]$hits.Add(('{0}+0x{1:x}' -f $m.N, ($a - $m.B))); break } } }
                Write-Host "        thread $($t.Id) ($($t.ThreadState)/$($t.WaitReason)): $(($hits | Select-Object -First 18) -join '  <  ')"
            }
        } catch { Write-Host "        stack sample failed: $_" }
        Write-Host "        its setup log:"
        Get-Content (Join-Path $testTmp 'kinoz-setup.log') -Tail 40 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "        $_" }
        Get-ChildItem $testTmp -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "        in test folder: $($_.Name)" }
        Write-Host "        trail: $(if (Test-Path $env:KINOZ_BREADCRUMB) { (Get-Content $env:KINOZ_BREADCRUMB) -join ' | ' } else { '(no line written: it never reached the first line)' })"
        DumpEvents
        Write-Host "        error reporting processes: $((Get-Process -Name WerFault, WerFaultSecure -ErrorAction SilentlyContinue | ForEach-Object { $_.Id }) -join ', ')"
        $files = @(); try { $files = @($p.Modules | ForEach-Object { $_.FileName }) } catch {}
        Write-Host "        modules: $((($files | ForEach-Object { Split-Path -Leaf $_ }) -join ' '))"
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        if ($env:GITHUB_ACTIONS -eq 'true' -and $file -like '*kinoz.exe' -and -not $script:experimented) {
            $script:experimented = $true
            Write-Host "        EXPERIMENTS (the same program started in other ways, 20 s each):"
            $copy = Join-Path $env:RUNNER_TEMP 'kz-copy'; Remove-Item $copy -Recurse -Force -ErrorAction SilentlyContinue
            Copy-Item (Split-Path -Parent $file) $copy -Recurse
            $tests = @(
                @{ n = 'copied to the runner temp folder, hidden'; f = (Join-Path $copy 'kinoz.exe'); a = @('--doctor-text'); st = 'Hidden'; env = @{} },
                @{ n = 'same folder, normal window style'; f = $file; a = @('--doctor-text'); st = 'Normal'; env = @{} },
                @{ n = 'minimal platform forced'; f = $file; a = @('--doctor-text'); st = 'Hidden'; env = @{ QT_QPA_PLATFORM = 'minimal' } },
                @{ n = 'with the silent/off-screen test switches'; f = $file; a = @('--doctor-text'); st = 'Hidden'; env = @{ KINOZ_SILENT = '1'; KINOZ_OFFSCREEN = '1' } }
            )
            # and the last release, installed the normal way on this disposable machine: does that kinoz start here?
            try {
                $old = Join-Path $env:RUNNER_TEMP 'kz-040-setup.exe'
                Invoke-WebRequest -Uri 'https://github.com/p4inz-code/kinoz/releases/download/v0.4.0/kinoz-Setup-0.4.0.exe' -OutFile $old -TimeoutSec 120
                $dest = Join-Path $env:RUNNER_TEMP 'kz-040'
                $i = Start-Process -FilePath $old -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=`"$dest`"") -PassThru
                if (-not $i.WaitForExit(240000)) { Write-Host "          0.4.0 setup: STILL RUNNING after 240 s"; Stop-Process -Id $i.Id -Force -ErrorAction SilentlyContinue }
                else { Write-Host "          0.4.0 setup: ended, exit code $($i.ExitCode), kinoz.exe there: $(Test-Path (Join-Path $dest 'kinoz.exe'))" }
                if (Test-Path (Join-Path $dest 'kinoz.exe')) {
                    $q = Start-Process -FilePath (Join-Path $dest 'kinoz.exe') -ArgumentList @('--doctor-text') -PassThru -WindowStyle Hidden
                    $done = $q.WaitForExit(30000)
                    Write-Host "          release 0.4.0 started the same way: $(if ($done) { "ended, exit code $($q.ExitCode)" } else { 'STILL STUCK' })"
                    if (-not $done) { Stop-Process -Id $q.Id -Force -ErrorAction SilentlyContinue }
                }
            } catch { Write-Host "          0.4.0 experiment failed: $_" }
            foreach ($t in $tests) {
                foreach ($k in $t.env.Keys) { Set-Item "Env:$k" $t.env[$k] }
                $env:KINOZ_BREADCRUMB = Join-Path $Work 'bc-exp.txt'; Remove-Item $env:KINOZ_BREADCRUMB -ErrorAction SilentlyContinue
                $q = Start-Process -FilePath $t.f -ArgumentList $t.a -PassThru -WindowStyle $t.st
                $done = $q.WaitForExit(20000)
                $trail = if (Test-Path $env:KINOZ_BREADCRUMB) { (Get-Content $env:KINOZ_BREADCRUMB) -join ' | ' } else { 'no trail' }
                Write-Host "          $($t.n): $(if ($done) { "ended, exit code $($q.ExitCode)" } else { 'STILL STUCK' }); $trail"
                if (-not $done) { Stop-Process -Id $q.Id -Force -ErrorAction SilentlyContinue }
                foreach ($k in $t.env.Keys) { Remove-Item "Env:$k" -ErrorAction SilentlyContinue }
            }
        }
        throw "$(Split-Path -Leaf $file) hung"
    }
    return $p
}
function Setup([string[]]$a) {
    $rf = Join-Path $Work 'result.json'
    Remove-Item $rf -ErrorAction SilentlyContinue
    $p = RunProc $exe (@('--installer', '--silent', '--test-root', $name, '--result-file', "`"$rf`"") + $a)
    if ($p.ExitCode -lt 0) { Write-Host "  CRASH kinoz.exe ended with exit code $($p.ExitCode) (0x$('{0:X}' -f $p.ExitCode))"; DumpEvents }
    $r = $null; if (Test-Path $rf) { $r = Get-Content $rf -Raw | ConvertFrom-Json }
    return [pscustomobject]@{ Code = $p.ExitCode; Result = $r }
}
function WaitGone($path, $sec = 20) { for ($i = 0; $i -lt $sec * 4; $i++) { if (-not (Test-Path $path)) { return $true }; Start-Sleep -Milliseconds 250 }; return -not (Test-Path $path) }

try {
    # 0. the payload, built the same way as for a release
    "payload"
    & (Join-Path $PSScriptRoot 'make-payload.ps1') | Out-Null
    $payload = Join-Path $Work 'payload'
    New-Item -ItemType Directory -Force $payload | Out-Null
    tar -x -f (Join-Path $Root 'dist\payload.zip') -C $payload
    $man = Get-Content (Join-Path $payload 'manifest.json') -Raw | ConvertFrom-Json
    $ver = $man.version
    Check ($man.files.Count -gt 20) "payload has $($man.files.Count) files, version $ver"
    Check (Test-Path (Join-Path $payload 'vcruntime140.dll')) "payload carries the Visual C++ runtime"
    Check (-not (Test-Path (Join-Path $payload 'vc_redist.x64.exe'))) "payload has no separate runtime installer"
    $inst = Join-Path $Work 'inst\kinoz'
    $common = @('--payload', "`"$payload`"", '--dest', "`"$inst`"", '--no-launch')

    # 1. clean install
    "clean install"
    $r = Setup ($common + @('--no-rightclick'))
    Check ($r.Code -eq 0) "exit code 0 (got $($r.Code)) $($r.Result.error)"
    Check (Test-Path "$inst\kinoz.exe") "kinoz.exe installed"
    Check (Test-Path "$inst\install.json") "install record written"
    Check (Test-Path "$inst\manifest.json") "manifest copied"
    $bad = 0; foreach ($f in $man.files) { $p = Join-Path $inst $f.p; if (-not (Test-Path $p) -or (Get-FileHash $p -Algorithm SHA256).Hash.ToLower() -ne $f.h) { $bad++ } }
    Check ($bad -eq 0) "every installed file matches its hash ($bad differ)"
    Check (-not (Test-Path "$inst\.kz-stage")) "no stage folder left"
    $u = Get-ItemProperty $uninstKey -ErrorAction SilentlyContinue
    Check ($u -and $u.DisplayVersion -eq $ver) "Apps entry has version $ver"
    Check ($u -and $u.InstallLocation -eq $inst) "Apps entry points at the install folder"
    Check ($u -and $u.InstallDate) "Apps entry has an install date"
    Check (Test-Path "$testTmp\shortcuts\kinoz.lnk") "Start Menu shortcut created (in the test folder)"
    Check (Test-Path "$regRoot\Software\Microsoft\Windows\CurrentVersion\App Paths\kinoz.exe") "Win+R command registered"
    Check (Test-Path "$regRoot\Software\Classes\kinoz.Media") "Open with registered"
    Check (-not (Test-Path "$regRoot\Software\Classes\SystemFileAssociations\.mp4\shell\kinoz")) "right-click entry not added (it was switched off)"
    $real = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\kinoz" -ErrorAction SilentlyContinue
    Check ($null -eq $real -or $real.InstallLocation -ne $inst) "the real registry was not touched"

    # 2. update keeps the first choices, restores a damaged file, removes files a newer version dropped
    "update"
    $rec = Get-Content "$inst\install.json" -Raw | ConvertFrom-Json
    $dropped = Join-Path $inst 'old-dropped.dll'
    Set-Content $dropped 'x'
    $rec.files += [pscustomobject]@{ p = 'old-dropped.dll'; s = 1; h = ('0' * 64) }
    [IO.File]::WriteAllText("$inst\install.json", ($rec | ConvertTo-Json -Depth 6 -Compress), (New-Object Text.UTF8Encoding($false)))
    Set-Content (Join-Path $inst 'LICENSE') 'tampered'
    Set-Content (Join-Path $inst 'mine.txt') 'a file of the user'
    $r = Setup $common
    Check ($r.Code -eq 0) "update exit code 0 (got $($r.Code)) $($r.Result.error)"
    Check (-not (Test-Path $dropped)) "a file the new version no longer has was removed"
    Check ((Get-FileHash "$inst\LICENSE" -Algorithm SHA256).Hash -eq (Get-FileHash "$payload\LICENSE" -Algorithm SHA256).Hash) "a tampered file was replaced"
    Check (Test-Path "$inst\mine.txt") "the user's own file in the folder stayed"
    Check (-not (Test-Path "$regRoot\Software\Classes\SystemFileAssociations\.mp4\shell\kinoz")) "the earlier choice (no right-click menu) was remembered"

    # 3. a newer version is installed: refuse, unless asked on purpose
    "downgrade guard"
    Set-ItemProperty $uninstKey -Name DisplayVersion -Value '99.0.0'
    Set-Content (Join-Path $inst 'LICENSE') 'marker'
    $r = Setup $common
    Check ($r.Code -eq 3) "refused with exit code 3 (got $($r.Code))"
    Check ((Get-Content "$inst\LICENSE" -Raw).Trim() -eq 'marker') "nothing was changed by the refused setup"
    $r = Setup ($common + @('--allow-downgrade'))
    Check ($r.Code -eq 0) "allowed when asked on purpose (got $($r.Code))"
    Check ((Get-ItemProperty $uninstKey).DisplayVersion -eq $ver) "version entry is back to $ver"

    # 4. damaged setup files: refuse before touching the install
    "damaged setup files"
    $dp = Join-Path $Work 'payload-bad'
    Copy-Item $payload $dp -Recurse
    Set-Content (Join-Path $dp 'LICENSE') 'broken download'
    Set-Content (Join-Path $inst 'LICENSE') 'marker2'
    $r = Setup @('--payload', "`"$dp`"", '--dest', "`"$inst`"", '--no-launch')
    Check ($r.Code -eq 1) "refused with exit code 1 (got $($r.Code))"
    Check ((Get-Content "$inst\LICENSE" -Raw).Trim() -eq 'marker2') "the install was not touched"
    Remove-Item $dp -Recurse -Force

    # 5. a locked file in the middle of an update: everything is rolled back
    "locked file rolls back"
    Set-Content (Join-Path $inst 'LICENSE') 'marker3'
    $locked = [IO.File]::Open("$inst\ADDITIONAL_TERMS.md", 'Open', 'Read', 'None')
    try {
        $r = Setup $common
    } finally { $locked.Close() }
    Check ($r.Code -eq 1) "failed with exit code 1 (got $($r.Code))"
    Check ((Get-Content "$inst\LICENSE" -Raw).Trim() -eq 'marker3') "files replaced before the failure were put back"
    Check (Test-Path "$inst\kinoz.exe") "kinoz.exe is still there"
    Check (-not (Test-Path "$inst\.kz-stage")) "no stage folder left after the failure"
    $r = Setup $common
    Check ($r.Code -eq 0) "the next try works (got $($r.Code))"

    # 6. repair: the Doctor puts back a missing shortcut
    "repair"
    Remove-Item "$testTmp\shortcuts\kinoz.lnk" -Force
    $p = RunProc $exe @('--doctor', '--silent', '--test-root', $name, '--payload', "`"$payload`"")
    Check (Test-Path "$testTmp\shortcuts\kinoz.lnk") "the Start Menu shortcut was recreated"

    # 7. destination rules
    "destination rules"
    $pf = Join-Path $env:ProgramFiles 'kinoz-should-never-exist'
    $r = Setup @('--payload', "`"$payload`"", '--dest', "`"$pf`"", '--no-launch')
    Check ($r.Code -eq 1 -and -not (Test-Path $pf)) "Program Files is refused and nothing is created"
    $busy = Join-Path $Work 'busy'
    New-Item -ItemType Directory -Force $busy | Out-Null
    Set-Content (Join-Path $busy 'photo.txt') 'someone else'
    Remove-ItemProperty -Path (Split-Path $uninstKey) -Name kinoz -ErrorAction SilentlyContinue
    Remove-Item $uninstKey -Recurse -Force -ErrorAction SilentlyContinue                       # act like a first install again
    $r = Setup @('--payload', "`"$payload`"", '--dest', "`"$busy`"", '--no-launch')
    Check ($r.Code -eq 0 -and (Test-Path "$busy\kinoz\kinoz.exe") -and -not (Test-Path "$busy\kinoz.exe")) "a folder with other files gets a kinoz subfolder"
    Check (Test-Path "$busy\photo.txt") "the other files stayed"
    # a folder that holds only the data of an earlier install (uninstalled with "keep my data") is reused as it is
    Remove-Item $uninstKey -Recurse -Force -ErrorAction SilentlyContinue
    $dd = Join-Path $Work 'dataonly'
    New-Item -ItemType Directory -Force "$dd\data" | Out-Null
    Set-Content "$dd\data\settings.json" '{"volume":42}'
    $r = Setup @('--payload', "`"$payload`"", '--dest', "`"$dd`"", '--no-launch')
    Check ($r.Code -eq 0 -and (Test-Path "$dd\kinoz.exe") -and -not (Test-Path "$dd\kinoz\kinoz.exe")) "reinstalling over kept data installs in place"
    Check ((Get-Content "$dd\data\settings.json" -Raw) -match '42') "and the kept data is still there"
    Remove-Item $uninstKey -Recurse -Force -ErrorAction SilentlyContinue
    $r = Setup @('--payload', "`"$payload`"", '--dest', "`"$busy`"", '--no-launch')            # the next step expects the "busy" install to be registered

    # 8. uninstall keeps what is not kinoz's, removes the rest
    "uninstall"
    $inst2 = "$busy\kinoz"
    Set-Content "$inst2\mine.txt" 'a file of the user'
    New-Item -ItemType Directory -Force "$inst2\data" | Out-Null
    Set-Content "$inst2\data\settings.json" '{}'
    $r = Setup @('--uninstall', '--dest', "`"$inst2`"")
    Check ($r.Code -eq 0) "uninstall exit code 0 (got $($r.Code)) $($r.Result.error)"
    Check (WaitGone "$inst2\kinoz.exe") "program files removed"
    Check (WaitGone "$inst2\Qt6Core.dll") "Qt files removed"
    Check (Test-Path "$inst2\data\settings.json") "data kept when not asked to delete it"
    Check (Test-Path "$inst2\mine.txt") "the user's own file stayed"
    Check (-not (Test-Path "$busy\kinoz\manifest.json")) "the setup's own files are gone"
    Check (-not (Test-Path "$regRoot\Software\Microsoft\Windows\CurrentVersion\Uninstall\kinoz")) "the Apps entry is gone"
    Check (-not (Test-Path "$testTmp\shortcuts\kinoz.lnk")) "the Start Menu shortcut is gone"
    Check (Test-Path "$busy\photo.txt") "the neighbouring file was never touched"

    # 9. the real single-file Setup.exe: unpacks, forwards its options, hands back the exit code, leaves no temp files
    if ($Setup) {
        "Setup.exe wrapper"
        if (-not [IO.Path]::IsPathRooted($Setup)) { $Setup = Join-Path $Root $Setup }
        Remove-Item $uninstKey -Recurse -Force -ErrorAction SilentlyContinue
        $wdest = Join-Path $Work 'wrapped\kinoz'
        $before = @(Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'is-*' -ErrorAction SilentlyContinue).Count
        $p = RunProc $Setup @('/SILENT', "/DIR=`"$wdest`"", '/NOLAUNCH=1', "/TESTROOT=$name") 240 'Normal'
        Check ($p.ExitCode -eq 0) "Setup.exe /SILENT exit code 0 (got $($p.ExitCode))"
        Check (Test-Path "$wdest\kinoz.exe") "Setup.exe installed into /DIR"
        Check ((Get-ItemProperty $uninstKey -ErrorAction SilentlyContinue).DisplayVersion -eq $ver) "Setup.exe wrote the Apps entry (test registry)"
        for ($i = 0; $i -lt 40; $i++) { $after = @(Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'is-*' -ErrorAction SilentlyContinue).Count; if ($after -le $before) { break }; Start-Sleep -Milliseconds 250 }
        Check ($after -le $before) "a successful Setup.exe left no temp folders behind"
        Set-ItemProperty $uninstKey -Name DisplayVersion -Value '99.0.0'
        $p = RunProc $Setup @('/SILENT', "/DIR=`"$wdest`"", '/NOLAUNCH=1', "/TESTROOT=$name") 240 'Normal'
        Check ($p.ExitCode -eq 3) "Setup.exe passes on exit code 3 for a newer install (got $($p.ExitCode))"
        $p = RunProc $Setup @('/SILENT', "/DIR=`"$wdest`"", '/NOLAUNCH=1', '/ALLOWDOWNGRADE=1', "/TESTROOT=$name") 240 'Normal'
        Check ($p.ExitCode -eq 0) "Setup.exe /ALLOWDOWNGRADE=1 works (got $($p.ExitCode))"
        $r = Setup @('--uninstall', '--dest', "`"$wdest`"")
        Check ($r.Code -eq 0 -and (WaitGone "$wdest\kinoz.exe")) "the wrapped install can be uninstalled"
    }

}
finally {
    Remove-Item "HKCU:\Software\kinoz-test\$name" -Recurse -Force -ErrorAction SilentlyContinue
    if ((Get-ChildItem "HKCU:\Software\kinoz-test" -ErrorAction SilentlyContinue | Measure-Object).Count -eq 0) { Remove-Item "HKCU:\Software\kinoz-test" -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item $testTmp -Recurse -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
}
""
if ($fails.Count -gt 0) { "FAILED: $($fails.Count) of $n checks"; $fails | ForEach-Object { "  - $_" }; exit 1 }
"installer test: all $n checks passed"
