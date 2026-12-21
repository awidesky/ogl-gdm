<#
.SYNOPSIS
    Bulk smoke test for an ogl-gdm artifact on Windows.

.DESCRIPTION
    Runs the tutorial executables from inside their own directory (assets load
    relative to it), and reports whether they ran.

    Interactive (the default): no timeout and no kill - the script waits until you
    close each window (Esc), then moves on to the next one, with the executable's
    output straight in this console. This is the mode for actually using the
    tutorials, and for reading what the gdm probe at the payload root prints about
    this machine.

    Every executable runs, all of them: four source directories hold two or three
    (tutorial09_vbo_indexing, misc05_picking, t16, t18) and they are separate
    demos, not duplicates of each other - misc05_picking alone covers glReadPixels
    picking, custom ray-box intersection and Bullet physics.

    Whatever ships in the payload is picked up automatically - an executable at
    the root (gdm's gdm_example_1_HelloWindow prints the GL/GLSL and GPU info of
    the machine it runs on) needs no entry anywhere.

    A downloaded artifact carries the "Mark of the Web", which blocks the
    executables; the script removes it. Optionally it also adds a Windows
    Defender exclusion, because unsigned executables are scanned on every launch
    (that needs an elevated shell, and is skipped with a warning if it fails).

    At the end it waits for Enter, so the output does not vanish with the window.

    "running scripts is disabled on this system" (PSSecurityException): the
    execution policy is checked before this file is read, so nothing in here can
    prevent it. Run smoke-test.cmd next to this file (it does the bypass for you),
    or allow it for one run only - no permanent change - with either:
        powershell -NoProfile -ExecutionPolicy Bypass -File .\smoke-test.ps1
    or, in an already open PowerShell, for that window only:
        Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

.PARAMETER LogFile
    Positional. Write everything - this script's messages and the executables'
    own output - to this file instead of the console (no "Press Enter" pause).

.PARAMETER List
    Only print the executables that would run.

.PARAMETER Timed
    Opt out of the interactive default. Let each executable run for the given
    number of seconds and then kill it: a quick pass over the whole set for when
    nobody is watching. Its output still appears in this console. Surviving there
    proves each starts, finds its assets and loads its libraries, but not that it
    renders.

.PARAMETER DefenderBypass
    Add an exclusion for the payload directory to Windows Defender.

.EXAMPLE
    .\smoke-test.ps1
.EXAMPLE
    .\smoke-test.ps1 -DefenderBypass
.EXAMPLE
    .\smoke-test.ps1 -Timed 3
.EXAMPLE
    .\smoke-test.ps1 hello.txt
#>
[CmdletBinding()]
param(
    [string]$LogFile,         # save everything to this file instead of the console
    [switch]$List,
    [int]$Timed = 0,          # 0 = interactive (wait for the window to close)
    [switch]$DefenderBypass,
    # Passed only to the child that -LogFile starts. A switch, not an environment
    # variable: run as .\smoke-test.ps1 this script shares the caller's session,
    # so a variable would stay set in that console and turn the next run's
    # -LogFile into console output.
    [Parameter(DontShow)][switch]$Redirected
)

# -LogFile: run this same script again with the OS-level redirect `> file 2>&1`.
# The redirect is on the process handles, so the executables' own output lands in
# the file too (Start-Transcript would miss it), unchanged and in order.
if ($LogFile -and -not $Redirected) {
    $LogFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LogFile)
    $fwd = @('-Redirected')
    if ($List) { $fwd += '-List' }
    if ($PSBoundParameters.ContainsKey('Timed')) { $fwd += '-Timed', $Timed }
    if ($DefenderBypass) { $fwd += '-DefenderBypass' }
    Write-Host "writing all output to $LogFile"
    cmd /c "powershell -NoProfile -File `"$PSCommandPath`" $fwd > `"$LogFile`" 2>&1"
    exit $LASTEXITCODE
}

$ErrorActionPreference = 'Stop'
# only a value that was actually passed is checked: absent means interactive,
# whose sentinel is the same 0
if ($PSBoundParameters.ContainsKey('Timed') -and $Timed -lt 1) {
    throw '-Timed needs a number of seconds, for example: -Timed 5.'
}
$interactive = ($Timed -eq 0)
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location -LiteralPath $here

function Start-ConsoleProcess {
    # UseShellExecute = $false hands the child this console's own handles, so its
    # output goes straight to the console. Running it through PowerShell (the
    # call operator, or Start-Process) routes the output through PowerShell,
    # which re-emits every line: a native program writing CRLF then gets a blank
    # line after each of its lines.
    param([System.IO.FileInfo]$Exe)
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $Exe.FullName
    $startInfo.WorkingDirectory = $Exe.DirectoryName
    $startInfo.UseShellExecute = $false
    [System.Diagnostics.Process]::Start($startInfo)
}

# 1. let a downloaded copy run.
#    Remove the Mark of the Web: without it Windows refuses, or prompts for, each
#    file that came out of an archive.
Get-ChildItem -LiteralPath $here -Recurse -File -Force |
    Unblock-File -ErrorAction SilentlyContinue

if ($DefenderBypass) {
    try {
        Add-MpPreference -ExclusionPath $here -ErrorAction Stop
        Write-Host "Defender exclusion added for $here"
    }
    catch {
        Write-Warning "Could not add a Defender exclusion (run in an elevated PowerShell): $($_.Exception.Message)"
    }
}

# 2. the executables: every executable inside a tutorial directory, plus one
#    shipped beside them at the payload root (gdm_example_1_HelloWindow, once the
#    gdm examples are built and packaged, prints the machine's GL/GLSL info).
#    The payload layout needs no list of names to keep in sync with the build.
$found = Get-ChildItem -LiteralPath $here -Recurse -Filter *.exe -File |
    Where-Object { $_.FullName -notlike "$here\lib\*" } |
    Sort-Object FullName

if (-not $found) {
    Write-Host "No executables found under $here (wrong directory?)"
    exit 2
}

# every executable: a directory with two or three of them holds separate
# demos (misc05_picking covers picking via three different techniques)
$executables = $found

if ($interactive) {
    Write-Host "smoke test: $(@($executables).Count) executables, close each window to move on"
} else {
    Write-Host "smoke test: $(@($executables).Count) executables, ${Timed}s each"
}
Write-Host "root: $here"

$passed = 0
$failed = 0
foreach ($exe in $executables) {
    if ($List) {
        Write-Host "  $($exe.FullName)"
        continue
    }

    # a separator per executable, so the console can be read - or split at - the
    # boundary between runs
    Write-Host ""
    Write-Host "========== $($exe.Name) =========="
    if ($interactive) {
        # no timeout and no kill: it runs attached to this console, and the
        # script waits until its window is closed (Esc)
        try {
            $process = Start-ConsoleProcess $exe
        }
        catch {
            $failed++
            Write-Host "FAIL  $($exe.Name) (could not start: $($_.Exception.Message))"
            continue
        }
        $process.WaitForExit()
        if ($process.ExitCode -eq 0) {
            $passed++
            Write-Host "PASS  $($exe.Name) (closed)"
        }
        else {
            $failed++
            Write-Host "FAIL  $($exe.Name) (exit $($process.ExitCode))"
        }
        continue
    }

    # timed: same console output, but killed after a few seconds
    try {
        $process = Start-ConsoleProcess $exe
    }
    catch {
        # one executable that cannot even start must not stop the whole run
        $failed++
        Write-Host "FAIL  $($exe.Name) (could not start: $($_.Exception.Message))"
        continue
    }

    Start-Sleep -Seconds $Timed

    if (-not $process.HasExited) {
        # kill the tree: these executables do not spawn helpers, but be sure
        try {
            taskkill /PID $process.Id /T /F 2>&1 | Out-Null
        }
        catch {
            Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        }
        $passed++
        Write-Host "PASS  $($exe.Name)"
    }
    else {
        # A clean exit is a pass - the tutorials normally loop until you close
        # them, so exiting at all is unusual, but exiting *successfully* is not
        # a failure of the artifact.
        if ($process.ExitCode -eq 0) {
            $passed++
            Write-Host "PASS  $($exe.Name) (exited cleanly)"
        }
        else {
            $failed++
            Write-Host "FAIL  $($exe.Name) (exit $($process.ExitCode))"
        }
    }
}

if ($List) { exit 0 }

Write-Host ''
Write-Host "$passed passed, $failed failed"

# hold the console open so the output above can be read
Write-Host ''
if (-not $Redirected) { try { Read-Host 'Press Enter to exit' | Out-Null } catch { } }

if ($failed -ne 0) { exit 1 }
