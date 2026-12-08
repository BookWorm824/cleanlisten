# CleanListen setup (Windows 10/11). Run via "Install CleanListen.bat".
# Installs into %LOCALAPPDATA%\CleanListen. No admin rights needed.
#
# It shows a setup window (Windows Forms, part of Windows: Welcome, the steps with a bar, Finish)
# and does the work beside it in a runspace of its own; the black console window stays hidden.
# If the window can't be shown, it says the same in the console instead (also with -Text).
# The same window as CleanView Save's setup (BookWorm824/cleanview e0dbbf6, 2026-12-08).
# Keep this file plain ASCII: Windows PowerShell 5.1 reads a file without a BOM as ANSI, so
# other characters are made with [char]. Never give two variables names that differ only in case:
# PowerShell treats them as one.
#
# For tests only: CLEANLISTEN_SETUP_ROOT installs there instead (shortcuts go in a folder inside it,
# nothing is opened at the end); CLEANLISTEN_SETUP_SHOTS saves a picture of each page there and
# clicks through by itself; CLEANLISTEN_SETUP_FAIL_AT=<step> stops at that step as a failure would;
# CLEANLISTEN_SETUP_CANCEL_AT=<step> presses Cancel while that step downloads;
# CLEANLISTEN_SETUP_NO_OTHERS downloads everything as a new PC does (no copying from CleanView);
# CLEANLISTEN_SETUP_OFFLINE uses the copy of CleanListen that came with setup;
# CLEANLISTEN_SETUP_NO_LOGO doesn't fetch the logo when setup has none with it.
param([switch]$Text)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Shown = 'CleanListen'
$Testing = [bool]$env:CLEANLISTEN_SETUP_ROOT
if ($Testing) { $Root = $env:CLEANLISTEN_SETUP_ROOT } else { $Root = Join-Path $env:LOCALAPPDATA 'CleanListen' }
$Here = $PSScriptRoot
$Dots = [string][char]0x2026
$Steps = @('Getting the newest CleanListen', 'Getting Python ready', 'Adding the speech tools',
           'Getting the audio tools', 'Getting the speech model', 'Adding the CleanListen icon')
$Weights = @(0, 4, 7, 20, 22, 44, 3)        # each step's share of the bar (step 1 to 6)

# ---------------------------------------------------------------------------------------------
# The work. Runs in its own runspace and only talks to the window through $S.
# ---------------------------------------------------------------------------------------------
$Work = {
    param($S)
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $env:PYTHONUNBUFFERED = '1'             # pip's lines reach its log as they happen

    $Shown  = 'CleanListen'
    $Root   = $S.Root
    $AppDir = Join-Path $Root 'app'
    $Venv   = Join-Path $Root 'venv'
    $Tmp    = Join-Path $Root 'downloads'
    $LogFile = Join-Path $Root 'setup_log.txt'
    # CleanView Save uses the same speech model and ffmpeg: copied (not shared) to skip downloading
    $CV     = Join-Path $env:LOCALAPPDATA 'CleanView\app'
    if ($S.NoOthers) { $CV = Join-Path $Root 'no CleanView' }
    $ModelName = 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8'
    $ModelUrl  = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/$ModelName.tar.bz2"
    $FfmpegUrl = 'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip'
    $PyInstallerUrl = 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe'
    # Where updates come from: setup takes the newest CleanListen from here too, so it never
    # installs an old copy (the copy that came with setup is only used when this PC is offline).
    $RepoUrl = 'https://raw.githubusercontent.com/BookWorm824/cleanlisten/main'
    $Dots = [string][char]0x2026

    function Log($t) {
        try { Add-Content -LiteralPath $LogFile -Value ('{0:HH:mm:ss} {1}' -f (Get-Date), $t) -Encoding UTF8 } catch {}
    }
    function Fail($text) { throw ('PLAIN:' + $text) }
    function Step($n) {
        $S.Step = $n; $S.Frac = 0.0; $S.Detail = ''
        Log "Step $n"
        if ("$($S.FailAt)" -eq "$n") { Fail "Couldn't reach the internet. Check the connection, then run setup again." }
    }
    function Say($detail, $frac = $null) {
        $S.Detail = $detail
        if ($null -ne $frac) { $S.Frac = [double]$frac }
    }
    function Q([string]$a) {
        # one argument as Windows programs read it
        if ($a -eq '') { return '""' }
        if ($a -notmatch '[\s"]') { return $a }
        return '"' + (($a -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"'
    }
    function Stop-Tree($id) {
        # a program this setup started, and what it started in turn
        Get-CimInstance Win32_Process -Filter "ParentProcessId=$id" -ErrorAction SilentlyContinue |
            ForEach-Object { Stop-Tree $_.ProcessId }
        Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
    }
    function Read-Shared($path) {
        # a file another program is still writing
        try {
            $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
            try { return (New-Object IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Dispose() }
        } catch { return '' }
    }
    function Show-Size($file) {
        $have = 0
        if (Test-Path -LiteralPath $file) { $have = (Get-Item -LiteralPath $file).Length }
        $mb = [Math]::Round($have / 1MB)
        if ($S.Total -gt 0) {
            Say ("Downloading$Dots {0} of {1} MB" -f $mb, [Math]::Round($S.Total / 1MB)) ([Math]::Min(0.95, 0.95 * $have / $S.Total))
        } else { Say ("Downloading$Dots {0} MB so far" -f $mb) }
    }
    function Run($exe, [string[]]$arguments, $watch = $null, $pieces = $null) {
        # Runs a program with no window of its own (it shares setup's hidden one), its output going
        # to the log. $watch: a file being downloaded, shown as it grows. $pieces: @(from, to):
        # pip's "Collecting" lines counted into the bar.
        $out = Join-Path $Tmp 'run_out.txt'
        $err = Join-Path $Tmp 'run_err.txt'
        Remove-Item -LiteralPath $out, $err -ErrorAction SilentlyContinue
        $line = ($arguments | ForEach-Object { Q $_ }) -join ' '
        Log ("> {0} {1}" -f (Split-Path $exe -Leaf), $line)
        $p = Start-Process -FilePath $exe -ArgumentList $line -NoNewWindow -PassThru `
                -RedirectStandardOutput $out -RedirectStandardError $err
        $null = $p.Handle                   # keeps its exit code
        while (-not $p.HasExited) {
            if ($S.Stop) { Stop-Tree $p.Id; throw 'STOPPED' }
            if ($watch) { Show-Size $watch }
            if ($pieces) {
                $n = ([regex]::Matches((Read-Shared $out), '(?m)^Collecting ')).Count
                if ($n -gt 0) {
                    Say ("Getting the pieces it needs ({0} so far)$Dots" -f $n) `
                        ($pieces[0] + ($pieces[1] - $pieces[0]) * [Math]::Min(1, $n / 20))
                }
            }
            Start-Sleep -Milliseconds 250
        }
        $p.WaitForExit()
        foreach ($f in $out, $err) {
            $t = Read-Shared $f
            if ($t) { Log $t.TrimEnd() }
        }
        Log ("  (ended with {0})" -f $p.ExitCode)
        return $p.ExitCode
    }
    function Get-File($url, $dest) {
        # a small file, quietly; $true when it came
        $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
        if (Test-Path $curl) {
            $code = Run $curl @('-L', '--fail', '--retry', '3', '-sS', '-o', $dest, $url)
            return ($code -eq 0 -and (Test-Path -LiteralPath $dest) -and (Get-Item -LiteralPath $dest).Length -gt 0)
        }
        try { Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing; return $true } catch { return $false }
    }
    function Download($url, $dest) {
        $S.Total = 0
        try {
            $r = [Net.WebRequest]::Create($url)
            $r.Method = 'HEAD'
            $r.Timeout = 15000
            $resp = $r.GetResponse()
            $S.Total = $resp.ContentLength
            $resp.Close()
        } catch { Log "  (size not known: $($_.Exception.Message))" }
        # curl.exe ships with Windows 10+ and is much faster than Invoke-WebRequest
        $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
        if (Test-Path $curl) {
            $code = Run $curl @('-L', '--fail', '--retry', '3', '-sS', '-o', $dest, $url) $dest
            if ($code -ne 0) { Fail "A download didn't finish. Check the internet connection, then run setup again." }
        } else {
            Say "Downloading$Dots"
            Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing
        }
        $S.Total = 0
    }
    function Get-NewestApp {
        # Every file in version.json's list, into a fresh folder first, so a half-finished
        # download never mixes with what's there. Returns the version, or $null.
        if ($S.Offline) { return $null }
        $new = Join-Path $Tmp 'app-download'
        if (Test-Path $new) { Remove-Item $new -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $new | Out-Null
        $vj = Join-Path $new 'version.json'
        Say "Asking GitHub for the newest copy$Dots" 0.02
        if (-not (Get-File "$RepoUrl/version.json" $vj)) { Log '  (no version.json from GitHub)'; return $null }
        $info = Get-Content $vj -Raw | ConvertFrom-Json
        $files = @($info.files | Where-Object { $_ -notmatch '[\\/]' })
        if ($files.Count -eq 0) { Log "  (the list of files looked wrong)"; return $null }
        $i = 0
        foreach ($f in $files) {
            $i++
            Say ("Downloading {0} of {1} files$Dots" -f $i, $files.Count) (0.05 + 0.9 * $i / $files.Count)
            if (-not (Get-File "$RepoUrl/$([uri]::EscapeDataString($f))" (Join-Path $new $f))) {
                Log "  ($f didn't download)"; return $null
            }
        }
        Copy-Item -Path (Join-Path $new '*') -Destination $AppDir -Force
        Remove-Item $new -Recurse -Force -ErrorAction SilentlyContinue
        return $info.version
    }
    function Copy-BundledApp {
        # Offline: the "app" folder that came with setup, or (setup run from a download of the
        # CleanListen page on GitHub) the files in the folder above it. $false if there's neither.
        $app = Join-Path $S.Here 'app'
        if (Test-Path (Join-Path $app 'CleanListen.pyw')) {
            Copy-Item -Path (Join-Path $app '*') -Destination $AppDir -Recurse -Force
            return $true
        }
        $up = Split-Path $S.Here -Parent
        $vj = Join-Path $up 'version.json'
        if ((Test-Path (Join-Path $up 'CleanListen.pyw')) -and (Test-Path $vj)) {
            foreach ($f in (Get-Content $vj -Raw | ConvertFrom-Json).files) {
                $src = Join-Path $up $f
                if (Test-Path $src) { Copy-Item -Path $src -Destination $AppDir -Force }
            }
            Copy-Item -Path $vj -Destination $AppDir -Force
            return $true
        }
        return $false
    }
    function Find-Python {
        # A Python 3.11-3.13 that includes tkinter (the window toolkit)
        $ErrorActionPreference = 'Continue'
        $check = 'import sys, tkinter; print(sys.executable)'
        $py = Get-Command py -ErrorAction SilentlyContinue
        if ($py) {
            foreach ($v in '3.12', '3.13', '3.11') {
                try {
                    $exe = (& py "-$v" -c $check 2>$null | Select-Object -Last 1)
                    if ($LASTEXITCODE -eq 0 -and $exe -and (Test-Path $exe)) { return $exe.Trim() }
                } catch {}
            }
        }
        foreach ($v in '312', '313', '311') {
            $exe = Join-Path $env:LOCALAPPDATA "Programs\Python\Python$v\python.exe"
            if (Test-Path $exe) {
                try {
                    & $exe -c $check *> $null
                    if ($LASTEXITCODE -eq 0) { return $exe }
                } catch {}
            }
        }
        return $null
    }

    try {
        New-Item -ItemType Directory -Force -Path $Root, $AppDir, $Tmp | Out-Null
        Log "---- $Shown setup ----"

        # 1. app files: the newest from GitHub; the copy that came with setup only when offline
        Step 1
        $got = Get-NewestApp
        if ($got) {
            Log "Version $got"
            Say "Version $got." 1
        } elseif (Copy-BundledApp) {
            Log 'Used the copy that came with setup.'
            Say "Used the copy that came with setup. $Shown updates itself once this computer is online." 1
        } else {
            Fail "Couldn't download $Shown. Check that this computer is on the internet, then run setup again."
        }
        # where updates come from (1.14.1's setup left this out, and CleanListen wouldn't open)
        $cfg = Join-Path $AppDir 'update.json'
        if (-not (Test-Path $cfg)) {
            [IO.File]::WriteAllText($cfg, '{"repo": "BookWorm824/cleanlisten", "branch": "main"}')
        }

        # 2. Python
        Step 2
        $python = Find-Python
        if (-not $python) {
            Say "Installing Python 3.12 (just for you, no administrator needed)$Dots" 0.1
            $winget = Get-Command winget -ErrorAction SilentlyContinue
            if ($winget) {
                Run $winget.Source @('install', '-e', '--id', 'Python.Python.3.12', '--scope', 'user', '--silent',
                    '--accept-package-agreements', '--accept-source-agreements') | Out-Null
                $python = Find-Python
            }
            if (-not $python) {
                $inst = Join-Path $Tmp 'python-installer.exe'
                Download $PyInstallerUrl $inst
                Say "Installing Python 3.12 (just for you, no administrator needed)$Dots" 0.6
                Run $inst @('/quiet', 'InstallAllUsers=0', 'PrependPath=0', 'Include_tcltk=1',
                    'Include_launcher=1', 'Include_test=0', 'Shortcuts=0') | Out-Null
                $python = Find-Python
            }
            if (-not $python) { Fail "Couldn't install Python by itself. Install Python 3.12 from python.org, then run this setup again." }
        }
        Log "Using $python"
        Say 'Python is ready.' 1

        # 3. CleanListen's own Python environment + libraries
        Step 3
        $vpy = Join-Path $Venv 'Scripts\python.exe'
        if (-not (Test-Path $vpy)) {
            Say "Making $Shown's own space for them$Dots" 0.02
            if ((Run $python @('-m', 'venv', $Venv)) -ne 0) { Fail "Couldn't make $Shown's own Python space. Run setup again." }
        }
        $pip = @('-m', 'pip', 'install', '--disable-pip-version-check', '--progress-bar', 'off')
        Say "Getting ready$Dots" 0.04
        Run $vpy ($pip + @('--upgrade', 'pip')) | Out-Null
        $code = Run $vpy ($pip + @('sherpa-onnx', 'numpy', 'beautifulsoup4', 'pypdf', 'pypdfium2')) -pieces @(0.1, 0.9)
        if ($code -ne 0) { Fail "Adding the speech tools didn't finish. Check the internet connection, then run setup again." }
        Say "Checking everything works$Dots" 0.95
        if ((Run $vpy @('-c', 'import sherpa_onnx, numpy, bs4, tkinter')) -ne 0) {
            Fail "The speech tools were added but won't start. Run setup again; if it happens again, send the file setup_log.txt from $Root."
        }
        Say 'Done.' 1

        # 4. ffmpeg (reads and writes the audio files)
        Step 4
        $bin = Join-Path $AppDir 'bin'
        New-Item -ItemType Directory -Force -Path $bin | Out-Null
        if (-not (Test-Path (Join-Path $bin 'ffmpeg.exe'))) {
            $cvbin = Join-Path $CV 'bin'
            if ((Test-Path (Join-Path $cvbin 'ffmpeg.exe')) -and (Test-Path (Join-Path $cvbin 'ffprobe.exe'))) {
                Say "Copying them from CleanView$Dots" 0.3
                Copy-Item (Join-Path $cvbin 'ffmpeg.exe'), (Join-Path $cvbin 'ffprobe.exe') $bin -Force
                Say 'Copied from CleanView.' 1
            } else {
                $zip = Join-Path $Tmp 'ffmpeg.zip'
                Download $FfmpegUrl $zip
                Say "Unpacking$Dots" 0.96
                $x = Join-Path $Tmp 'ffmpeg'
                if (Test-Path $x) { Remove-Item $x -Recurse -Force }
                Expand-Archive -Path $zip -DestinationPath $x -Force
                foreach ($exe in 'ffmpeg.exe', 'ffprobe.exe') {
                    $f = Get-ChildItem -Path $x -Recurse -Filter $exe | Select-Object -First 1
                    if (-not $f) { Fail "The audio tools' download looked wrong. Run setup again." }
                    Copy-Item $f.FullName $bin -Force
                }
                Remove-Item $x -Recurse -Force
                Remove-Item $zip -Force
                Say 'Done.' 1
            }
        } else { Say 'Already there.' 1 }

        # 5. speech model
        Step 5
        $models = Join-Path $AppDir 'models'
        $mdir = Join-Path $models $ModelName
        New-Item -ItemType Directory -Force -Path $models | Out-Null
        if (-not (Test-Path (Join-Path $mdir 'encoder.int8.onnx'))) {
            $cvm = Join-Path $CV "models\$ModelName"
            if ((Test-Path (Join-Path $cvm 'tokens.txt')) -and (Test-Path (Join-Path $cvm 'encoder.int8.onnx'))) {
                Say "Copying it from CleanView$Dots" 0.3
                Copy-Item $cvm $models -Recurse -Force
                Say 'Copied from CleanView.' 1
            } else {
                $tar = Join-Path $Tmp "$ModelName.tar.bz2"
                Download $ModelUrl $tar
                Say "Unpacking (this takes a minute or two)$Dots" 0.96
                $code = Run (Join-Path $env:SystemRoot 'System32\tar.exe') @('-xjf', $tar, '-C', $models)
                if ($code -ne 0 -or -not (Test-Path (Join-Path $mdir 'encoder.int8.onnx'))) { Fail "Unpacking the speech model didn't work. Run setup again." }
                Remove-Item $tar -Force
                Say 'Done.' 1
            }
        } else { Say 'Already there.' 1 }

        # 6. icon on the desktop and in the Start menu (CleanRead's and ReadAloud's icons are made
        # by CleanListen itself the first time it opens: shortcuts.py)
        Step 6
        $pyw = Join-Path $Venv 'Scripts\pythonw.exe'
        $launcher = Join-Path $AppDir 'launcher.pyw'      # checks GitHub for updates, then opens the app
        if ($S.Testing) {
            $places = @((Join-Path $Root 'test shortcuts\Programs'))
            if ($S.Desktop) { $places += (Join-Path $Root 'test shortcuts\Desktop') }
            $places | ForEach-Object { New-Item -ItemType Directory -Force -Path $_ | Out-Null }
        } else {
            $places = @([Environment]::GetFolderPath('Programs'))
            if ($S.Desktop) { $places += [Environment]::GetFolderPath('Desktop') }
        }
        $shell = New-Object -ComObject WScript.Shell
        foreach ($dir in $places) {
            if (-not $dir) { continue }
            $l = $shell.CreateShortcut((Join-Path $dir 'CleanListen.lnk'))
            $l.TargetPath = $pyw
            $l.Arguments = '"' + $launcher + '"'
            $l.WorkingDirectory = $AppDir
            $l.IconLocation = (Join-Path $AppDir 'icon.ico')
            $l.Description = 'Clean up audiobooks'
            $l.Save()
        }
        Say '' 1
        $S.Pyw = $pyw
        $S.Launcher = $launcher
        $S.AppDir = $AppDir
        Log 'All done.'
        $S.Done = $true
    }
    catch {
        $m = "$($_.Exception.Message)"
        if ($m -eq 'STOPPED') {
            $S.Stopped = $true
            Log 'Stopped by the person setting it up.'
        } else {
            Log ("Stopped: {0}`r`n{1}" -f $m, $_.ScriptStackTrace)
            if ($m.StartsWith('PLAIN:')) { $S.Error = $m.Substring(6) }
            else {
                $what = 'setting up'
                if ($S.Step -gt 0) { $what = $S.StepNames[$S.Step - 1].ToLower() }
                $S.Error = "Something went wrong while $what. Check the internet connection, then run setup again."
            }
        }
    }
    finally { $S.Finished = $true }
}

# ---------------------------------------------------------------------------------------------
# Starting the work, and the hidden console
# ---------------------------------------------------------------------------------------------
Add-Type -Namespace CleanListenSetup -Name Win -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int how);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
'@

$S = [hashtable]::Synchronized(@{
    Step = 0; Frac = 0.0; Detail = ''; Total = 0; Done = $false; Error = $null; Stop = $false
    Finished = $false; Stopped = $false; Desktop = $true; Here = $Here; Root = $Root
    Testing = $Testing; FailAt = $env:CLEANLISTEN_SETUP_FAIL_AT; StepNames = $Steps
    NoOthers = ($Testing -and $env:CLEANLISTEN_SETUP_NO_OTHERS)
    Offline = ($Testing -and $env:CLEANLISTEN_SETUP_OFFLINE)
})
$script:Ps = $null

function Start-Work {
    $rs = [RunspaceFactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'              # the shortcuts are made with COM
    $rs.Open()
    $script:Ps = [PowerShell]::Create()
    $script:Ps.Runspace = $rs
    [void]$script:Ps.AddScript($Work.ToString()).AddArgument($S)
    [void]$script:Ps.BeginInvoke()
}

function Overall {
    # how far along the whole setup is, 0 to 1
    $n = [int]$S.Step
    if ($S.Done) { return 1.0 }
    if ($n -le 0) { return 0.0 }
    $sum = 0
    for ($i = 1; $i -lt $n; $i++) { $sum += $Weights[$i] }
    return ($sum + $Weights[$n] * [Math]::Min(1.0, [double]$S.Frac)) / 100.0
}

function Open-App {
    if ($Testing -or -not $S.Pyw) { return }
    Start-Process -FilePath $S.Pyw -ArgumentList ('"' + $S.Launcher + '"') -WorkingDirectory $S.AppDir
}

function Note-Result {
    # tests read how it ended
    if ($Testing) {
        $how = 'unfinished'
        if ($S.Done) { $how = 'done' } elseif ($S.Stopped) { $how = 'stopped' } elseif ($S.Error) { $how = "failed: $($S.Error)" }
        Set-Content -LiteralPath (Join-Path $Root 'setup_result.txt') -Value $how -Encoding UTF8
    }
}

function Find-Picture($name) {
    # the logo: in the copy that came with setup, the folder above (a download of the GitHub
    # page) or an earlier install; else fetched from GitHub (setup can be just the .bat and this
    # file), giving up after a few seconds; $null when there's none
    foreach ($dir in (Join-Path $Here 'app'), (Split-Path $Here -Parent), (Join-Path $Root 'app')) {
        if (-not (Test-Path -LiteralPath (Join-Path $dir 'CleanListen.pyw'))) { continue }
        $p = Join-Path $dir $name
        if (Test-Path -LiteralPath $p) { return $p }
    }
    if ($env:CLEANLISTEN_SETUP_NO_LOGO) { return $null }
    $p = Join-Path $env:TEMP "cleanlisten_setup_$name"
    if (Test-Path -LiteralPath $p) { return $p }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri "https://raw.githubusercontent.com/BookWorm824/cleanlisten/main/$name" `
            -OutFile "$p.part" -UseBasicParsing -TimeoutSec 5
        Move-Item -LiteralPath "$p.part" -Destination $p -Force
        return $p
    } catch {
        Remove-Item -LiteralPath "$p.part" -ErrorAction SilentlyContinue
        return $null
    }
}

# ---------------------------------------------------------------------------------------------
# Text instead of the window (with -Text, or when the window can't open)
# ---------------------------------------------------------------------------------------------
function Show-InConsole {
    [CleanListenSetup.Win]::ShowWindow([CleanListenSetup.Win]::GetConsoleWindow(), 5) | Out-Null
    Write-Host "$Shown setup" -ForegroundColor White
    Write-Host 'This downloads about 700 MB and takes 5-15 minutes. Leave this window open.'
    Start-Work
    $was = -1; $said = ''
    while (-not $S.Finished) {
        if ($S.Step -ne $was) {
            $was = $S.Step
            if ($was -gt 0) { Write-Host ''; Write-Host ('[{0}/6] {1}{2}' -f $was, $Steps[$was - 1], $Dots) -ForegroundColor Cyan }
        }
        if ($S.Detail -and $S.Detail -ne $said -and $S.Detail -notmatch '^Downloading') { Write-Host "      $($S.Detail)"; $said = $S.Detail }
        Start-Sleep -Milliseconds 300
    }
    Write-Host ''
    if ($S.Done) {
        Write-Host "All done! $Shown is on your desktop. Opening it now$Dots" -ForegroundColor Green
        Open-App
    } else {
        Write-Host "Setup stopped: $($S.Error)" -ForegroundColor Red
        Write-Host "Nothing is broken. You can run setup again; it carries on from where it stopped."
        Write-Host "If you need help, send the file setup_log.txt from $Root."
        if (-not $Testing) { Read-Host 'Press Enter to close' | Out-Null }
    }
    Note-Result
}

# ---------------------------------------------------------------------------------------------
# The setup window
# ---------------------------------------------------------------------------------------------
function Show-Window {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [CleanListenSetup.Win]::SetProcessDPIAware() | Out-Null
    [Windows.Forms.Application]::EnableVisualStyles()
    $g = [Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
    $script:K = $g.DpiX / 96.0
    $g.Dispose()

    # CleanListen's own colours (cllook.py, Light)
    $ColBg = '#F6F3EE'; $ColSide = '#EFEAE2'; $ColInk = '#23211F'; $ColMuted = '#5C5852'
    $ColAccent = '#2F6F62'; $ColAccentDk = '#24574D'; $ColLine = '#E3DED6'; $ColWarn = '#A3362B'
    function P([double]$n) { return [int][Math]::Round($n * $script:K) }
    function C($hex) { return [Drawing.ColorTranslator]::FromHtml($hex) }
    function Font([double]$size, $style = 'Regular', $face = 'Segoe UI') { return New-Object Drawing.Font($face, $size, [Drawing.FontStyle]$style) }

    $W = 660; $H = 450; $BAR = 60; $LEFT = 210; $X = 238; $TEXT_W = $W - $X - 30

    $f = New-Object Windows.Forms.Form
    $f.Text = "$Shown Setup"
    $f.AutoScaleMode = 'None'
    $f.ClientSize = New-Object Drawing.Size((P $W), (P $H))
    $f.FormBorderStyle = 'FixedSingle'
    $f.MaximizeBox = $false
    $f.StartPosition = 'CenterScreen'
    $f.BackColor = [Drawing.Color]::White
    $f.Font = Font 10
    $ico = Find-Picture 'icon.ico'
    if ($ico) { try { $f.Icon = New-Object Drawing.Icon($ico) } catch {} }

    # the band on the left: the logo and the name
    $side = New-Object Windows.Forms.Panel
    $side.SetBounds(0, 0, (P $LEFT), (P ($H - $BAR)))
    $side.BackColor = C $ColSide
    $f.Controls.Add($side)
    $png = Find-Picture 'cleanlisten_logo.png'
    if ($png) {
        try {
            $big = [Drawing.Image]::FromFile($png)
            $n = P 128
            $small = New-Object Drawing.Bitmap($n, $n)
            $gr = [Drawing.Graphics]::FromImage($small)
            $gr.InterpolationMode = 'HighQualityBicubic'
            $gr.SmoothingMode = 'HighQuality'
            $gr.PixelOffsetMode = 'HighQuality'
            $gr.DrawImage($big, 0, 0, $n, $n)
            $gr.Dispose(); $big.Dispose()
            $pic = New-Object Windows.Forms.PictureBox
            $pic.Image = $small
            $pic.SetBounds([int](((P $LEFT) - $n) / 2), (P 52), $n, $n)
            $pic.BackColor = C $ColSide
            $side.Controls.Add($pic)
        } catch {}
    }
    $name = New-Object Windows.Forms.Label
    $name.Text = $Shown
    $name.Font = Font 15 'Bold'
    $name.ForeColor = C $ColInk
    $name.TextAlign = 'MiddleCenter'
    $name.SetBounds(0, (P 196), (P $LEFT), (P 34))
    $side.Controls.Add($name)
    $tag = New-Object Windows.Forms.Label
    $tag.Text = "Clean copies of the`naudiobooks you own"
    $tag.Font = Font 9.5
    $tag.ForeColor = C $ColMuted
    $tag.TextAlign = 'TopCenter'
    $tag.SetBounds(0, (P 232), (P $LEFT), (P 44))
    $side.Controls.Add($tag)

    # the bar along the bottom, with the buttons
    $footer = New-Object Windows.Forms.Panel
    $footer.SetBounds(0, (P ($H - $BAR)), (P $W), (P $BAR))
    $footer.BackColor = C $ColBg
    $f.Controls.Add($footer)
    $rule = New-Object Windows.Forms.Panel
    $rule.SetBounds(0, 0, (P $W), [Math]::Max(1, (P 1)))
    $rule.BackColor = C $ColLine
    $footer.Controls.Add($rule)
    $main = New-Object Windows.Forms.Button
    $main.SetBounds((P ($W - 260)), (P 13), (P 120), (P 34))
    $main.FlatStyle = 'Flat'
    $main.FlatAppearance.BorderSize = 0
    $main.FlatAppearance.MouseOverBackColor = C $ColAccentDk
    $main.BackColor = C $ColAccent
    $main.ForeColor = [Drawing.Color]::White
    $main.Font = Font 10 'Bold'
    $main.Cursor = 'Hand'
    $footer.Controls.Add($main)
    $other = New-Object Windows.Forms.Button
    $other.SetBounds((P ($W - 130)), (P 13), (P 110), (P 34))
    $other.UseVisualStyleBackColor = $true
    $footer.Controls.Add($other)
    $f.AcceptButton = $main

    # the pages
    function New-Page {
        $p = New-Object Windows.Forms.Panel
        $p.SetBounds((P $LEFT), 0, (P ($W - $LEFT)), (P ($H - $BAR)))
        $p.BackColor = [Drawing.Color]::White
        $p.Visible = $false
        $f.Controls.Add($p)
        $p.BringToFront()
        return $p
    }
    function Add-Text($page, $text, [ref]$y, $size = 10, $style = 'Regular', $color = $ColInk, $gap = 12, $lines = 0) {
        # a label as wide as the page's text; $lines: room kept for text set later
        $l = New-Object Windows.Forms.Label
        $l.Font = Font $size $style
        $l.ForeColor = C $color
        if ($lines -gt 0) {
            $l.AutoSize = $false
            $l.Size = New-Object Drawing.Size((P $TEXT_W), [int]($l.Font.Height * $lines + (P 2)))
        } else {
            $l.MaximumSize = New-Object Drawing.Size((P $TEXT_W), 0)
            $l.AutoSize = $true
        }
        $l.Text = $text
        $l.Location = New-Object Drawing.Point((P ($X - $LEFT)), $y.Value)
        $page.Controls.Add($l)
        $y.Value = $l.Bottom + (P $gap)
        return $l
    }

    $already = Test-Path (Join-Path $Root 'app\CleanListen.pyw')

    # Welcome
    $welcome = New-Page
    $y = P 34
    Add-Text $welcome "Welcome to $Shown" ([ref]$y) 17 'Regular' $ColInk 14 | Out-Null
    Add-Text $welcome "$Shown mutes bad language and cuts explicit scenes out of audiobooks you own. CleanRead (for ebooks) and ReadAloud come with it. Your own files are never changed." ([ref]$y) | Out-Null
    if ($already) {
        Add-Text $welcome "$Shown is already on this computer. Setup will set it up again and keep your settings and everything it has learned." ([ref]$y) | Out-Null
    }
    Add-Text $welcome "Setup downloads about 700 MB and takes 5 to 15 minutes. You don't need to be an administrator." ([ref]$y) 10 'Regular' $ColInk 18 | Out-Null
    $onDesk = New-Object Windows.Forms.CheckBox
    $onDesk.Text = "Put a $Shown icon on the desktop"
    $onDesk.Checked = $true
    $onDesk.AutoSize = $true
    $onDesk.Location = New-Object Drawing.Point((P ($X - $LEFT)), $y)
    $welcome.Controls.Add($onDesk)
    $y = $onDesk.Bottom + (P 22)
    Add-Text $welcome "It goes in your own user folder:`n$Root" ([ref]$y) 9 'Regular' $ColMuted | Out-Null

    # Setting up
    $working = New-Page
    $y = P 34
    Add-Text $working "Setting up $Shown" ([ref]$y) 17 'Regular' $ColInk 6 | Out-Null
    Add-Text $working "Please leave this window open. You can use your computer meanwhile." ([ref]$y) 9.5 'Regular' $ColMuted 16 | Out-Null
    $marks = @(); $names = @()
    for ($i = 0; $i -lt 6; $i++) {
        $m = New-Object Windows.Forms.Label
        $m.Font = Font 11 'Regular' 'Segoe UI Symbol'
        $m.SetBounds((P ($X - $LEFT)), $y, (P 26), (P 26))
        $m.TextAlign = 'MiddleLeft'
        $working.Controls.Add($m)
        $t = New-Object Windows.Forms.Label
        $t.Text = $Steps[$i]
        $t.SetBounds((P ($X - $LEFT + 28)), $y, (P ($TEXT_W - 28)), (P 26))
        $t.TextAlign = 'MiddleLeft'
        $working.Controls.Add($t)
        $marks += $m; $names += $t
        $y += P 27
    }
    $y += P 14
    $bar1 = New-Object Windows.Forms.ProgressBar
    $bar1.SetBounds((P ($X - $LEFT)), $y, (P $TEXT_W), (P 20))
    $bar1.Maximum = 1000
    $bar1.Style = 'Continuous'
    $working.Controls.Add($bar1)
    $y += P 28
    $detail = Add-Text $working ' ' ([ref]$y) 9.5 'Regular' $ColMuted 12 2

    # Finished
    $done = New-Page
    $y = P 34
    Add-Text $done "$Shown is ready" ([ref]$y) 17 'Regular' $ColInk 14 | Out-Null
    $whereNow = Add-Text $done ' ' ([ref]$y) 10 'Regular' $ColInk 12 1
    Add-Text $done "Choose an audiobook, tick what to remove, and $Shown does the rest. You always see what it found before anything is saved." ([ref]$y) 10 'Regular' $ColInk 12 | Out-Null
    Add-Text $done "CleanRead and ReadAloud get their own icons the first time $Shown opens." ([ref]$y) 9.5 'Regular' $ColMuted 22 | Out-Null
    $openNow = New-Object Windows.Forms.CheckBox
    $openNow.Text = "Open $Shown now"
    $openNow.Checked = $true
    $openNow.AutoSize = $true
    $openNow.Location = New-Object Drawing.Point((P ($X - $LEFT)), $y)
    $done.Controls.Add($openNow)

    # Didn't finish
    $failed = New-Page
    $y = P 34
    Add-Text $failed "Setup didn't finish" ([ref]$y) 17 'Regular' $ColWarn 14 | Out-Null
    $why = Add-Text $failed ' ' ([ref]$y) 10 'Regular' $ColInk 12 3
    Add-Text $failed "Nothing is broken. Running setup again carries on from where it stopped, so nothing is downloaded twice." ([ref]$y) 10 'Regular' $ColInk 18 | Out-Null
    $more = New-Object Windows.Forms.LinkLabel
    $more.Text = 'Show what happened'
    $more.AutoSize = $true
    $more.LinkColor = C $ColAccent
    $more.Location = New-Object Drawing.Point((P ($X - $LEFT)), $y)
    $more.Add_LinkClicked({ $log = Join-Path $Root 'setup_log.txt'; if (Test-Path $log) { Start-Process notepad.exe -ArgumentList ('"' + $log + '"') } })
    $failed.Controls.Add($more)

    $script:Page = ''
    $script:Shot = 0
    $script:Closing = $false
    $script:Launch = $false
    $script:SeenStep = -1

    function Save-Shot($what) {
        if (-not $env:CLEANLISTEN_SETUP_SHOTS) { return }
        $script:Shot++
        $bmp = New-Object Drawing.Bitmap($f.Width, $f.Height)
        $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $f.Width, $f.Height)))
        $bmp.Save((Join-Path $env:CLEANLISTEN_SETUP_SHOTS ('{0:00} {1}.png' -f $script:Shot, $what)), [Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
    }
    function Show-Page($which) {
        $script:Page = $which
        foreach ($p in $welcome, $working, $done, $failed) { $p.Visible = $false }
        $other.Visible = $true; $main.Visible = $true; $other.Enabled = $true
        switch ($which) {
            'welcome' { $welcome.Visible = $true; $main.Text = 'Install'; $other.Text = 'Cancel' }
            'working' { $working.Visible = $true; $main.Visible = $false; $other.Text = 'Cancel' }
            'done'    { $done.Visible = $true; $main.Text = 'Finish'; $other.Visible = $false }
            'failed'  { $failed.Visible = $true; $main.Text = 'Try again'; $other.Text = 'Close' }
        }
        if ($main.Visible) { $main.Focus() | Out-Null }
    }
    function Start-Setup {
        foreach ($key in 'Step', 'Frac') { $S[$key] = 0 }
        $S.Detail = ''; $S.Done = $false; $S.Error = $null; $S.Stop = $false; $S.Finished = $false; $S.Stopped = $false
        $S.Desktop = $onDesk.Checked
        $script:SeenStep = -1
        Show-Page 'working'
        Start-Work
    }
    function Update-Steps {
        $n = [int]$S.Step
        for ($i = 0; $i -lt 6; $i++) {
            if ($i + 1 -lt $n -or ($S.Done)) {
                $marks[$i].Text = [string][char]0x2714; $marks[$i].ForeColor = C $ColAccent
                $names[$i].ForeColor = C $ColInk; $names[$i].Font = Font 10
            } elseif ($i + 1 -eq $n) {
                $marks[$i].Text = [string][char]0x25B6; $marks[$i].ForeColor = C $ColAccent
                $names[$i].ForeColor = C $ColInk; $names[$i].Font = Font 10 'Bold'
            } else {
                $marks[$i].Text = [string][char]0x25CB; $marks[$i].ForeColor = C '#B9AFA2'
                $names[$i].ForeColor = C $ColMuted; $names[$i].Font = Font 10
            }
        }
    }

    $main.Add_Click({
        switch ($script:Page) {
            'welcome' { Start-Setup }
            'failed'  { Start-Setup }
            'done'    { $script:Launch = $openNow.Checked; $f.Close() }
        }
    })
    $other.Add_Click({ $f.Close() })
    $f.Add_FormClosing({
        param($sender, $e)
        if ($script:Page -ne 'working' -or $S.Finished) { return }
        if ($script:Closing) { $e.Cancel = $true; return }
        $sure = $env:CLEANLISTEN_SETUP_SHOTS -or ([Windows.Forms.MessageBox]::Show($f,
            "Stop setting up $Shown?`n`nYou can run setup again later. It carries on from where it stopped.",
            "$Shown Setup", 'YesNo', 'Question', 'Button2') -eq 'Yes')
        $e.Cancel = $true
        if ($sure) {
            $script:Closing = $true
            $script:CloseBy = (Get-Date).AddSeconds(20)
            $S.Stop = $true
            $other.Enabled = $false
            $detail.Text = "Stopping$Dots"
        }
    })

    $timer = New-Object Windows.Forms.Timer
    $timer.Interval = 150
    $timer.Add_Tick({
        if ($script:Page -ne 'working') { return }
        if ($script:Closing) {
            if ($S.Finished -or (Get-Date) -gt $script:CloseBy) { $timer.Stop(); $S.Finished = $true; $f.Close() }
            return
        }
        $d = "$($S.Detail)"
        if (-not $d) { $d = ' ' }
        if ($detail.Text -ne $d) { $detail.Text = $d }
        $bar1.Value = [int](1000 * (Overall))
        if ([int]$S.Step -ne $script:SeenStep) {
            $script:SeenStep = [int]$S.Step
            Update-Steps
            if ($script:SeenStep -gt 0) { $working.Refresh(); Save-Shot ("step {0}" -f $script:SeenStep) }
        }
        # tests: Cancel pressed while a step downloads
        if ($env:CLEANLISTEN_SETUP_CANCEL_AT -and "$($S.Step)" -eq $env:CLEANLISTEN_SETUP_CANCEL_AT -and $d -match 'of \d+ MB') {
            if (-not $script:ShotDownload) { $script:ShotDownload = $true; Save-Shot 'downloading' }
            if ($S.Frac -gt 0.2) { $f.Close(); return }
        }
        if ($S.Finished) {
            if ($S.Done) {
                Update-Steps
                if ($S.Desktop) { $whereNow.Text = "It's on your desktop and in the Start menu." }
                else { $whereNow.Text = "It's in the Start menu." }
                Show-Page 'done'
                Save-Shot 'ready'
                if ($env:CLEANLISTEN_SETUP_SHOTS) { $openNow.Checked = $false; $f.Close() }
            } elseif ($S.Stopped) {
                $f.Close()
            } else {
                $why.Text = $S.Error
                Show-Page 'failed'
                Save-Shot "didn't finish"
                if ($env:CLEANLISTEN_SETUP_SHOTS) { $f.Close() }
            }
        }
    })

    $f.Add_Shown({
        $f.Activate()
        if ($env:CLEANLISTEN_SETUP_SHOTS) {
            $f.Refresh()
            Save-Shot 'welcome'
            $onDesk.Checked = $true
            Start-Setup
        }
    })
    Show-Page 'welcome'
    $timer.Start()
    [void]$f.ShowDialog()
    $timer.Stop()
    if ($S.Done -and $script:Launch) { Open-App }
    Note-Result
}

# ---------------------------------------------------------------------------------------------
if ($Text) { Show-InConsole; return }
try {
    [CleanListenSetup.Win]::ShowWindow([CleanListenSetup.Win]::GetConsoleWindow(), 0) | Out-Null
    Show-Window
}
catch {
    # no window: the same in the console, which shows again
    try {
        New-Item -ItemType Directory -Force -Path $Root | Out-Null
        Add-Content -LiteralPath (Join-Path $Root 'setup_log.txt') -Encoding UTF8 `
            -Value ("The setup window couldn't open: {0}`r`n{1}" -f $_, $_.ScriptStackTrace)
    } catch {}
    if (-not $S.Finished -and $S.Step -eq 0 -and -not $script:Ps) { Show-InConsole }
    else {
        [CleanListenSetup.Win]::ShowWindow([CleanListenSetup.Win]::GetConsoleWindow(), 5) | Out-Null
        Write-Host "Setup stopped: $_" -ForegroundColor Red
        Write-Host "If you need help, send the file setup_log.txt from $Root."
        if (-not $Testing) { Read-Host 'Press Enter to close' | Out-Null }
    }
}
