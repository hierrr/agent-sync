# win-common.ps1 -- helpers shared by setup-machine.ps1 and win-watch.ps1 (Windows).
#
# Dot-source it:  . (Join-Path $PSScriptRoot 'win-common.ps1')
# Compatible with Windows PowerShell 5.1 and PowerShell 7.
#
# This file is ASCII only on purpose: Windows PowerShell 5.1 reads a BOM-less file
# in the ANSI code page, so any non-ASCII character here could be misread.

# --- Native command runner ---------------------------------------------------
# Runs an executable without a console window, with UTF-8 pipes, a timeout, and
# no stdin. Using this instead of `& exe args 2>&1` avoids two Windows PowerShell
# 5.1 problems: stderr lines becoming terminating errors under
# $ErrorActionPreference = 'Stop', and code-page mangling of non-ASCII output.

function ConvertTo-ArgString {
    # Quote an argument list for CreateProcess (CommandLineToArgvW rules).
    param([string[]]$Items)
    $parts = @()
    foreach ($a in $Items) {
        if ($null -eq $a) { $a = '' }
        if ($a -ne '' -and $a -notmatch '[\s"]') {
            $parts += $a
        } else {
            $s = $a -replace '(\\*)"', '$1$1\"'
            $s = $s -replace '(\\+)$', '$1$1'
            $parts += ('"' + $s + '"')
        }
    }
    return ($parts -join ' ')
}

function Stop-ProcessTree {
    # Kill a process AND its children. Process.Kill() alone leaves grandchildren running
    # (bash -> python -> claude), which would keep holding the output pipes and locks.
    param([System.Diagnostics.Process]$Process)
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = (Join-Path $env:SystemRoot 'System32\taskkill.exe')
        $psi.Arguments = '/T /F /PID ' + $Process.Id
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $k = [System.Diagnostics.Process]::Start($psi)
        [void]$k.StandardOutput.ReadToEnd()
        [void]$k.StandardError.ReadToEnd()
        [void]$k.WaitForExit(15000)
    } catch { }
    try { if (-not $Process.HasExited) { $Process.Kill() } } catch { }
}

function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [string]$WorkingDirectory = '',
        [int]$TimeoutSec = 120
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = ConvertTo-ArgString $ArgumentList
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
    # Python child processes: UTF-8 stdio and open() default, whatever the code page is.
    $env:PYTHONUTF8 = '1'

    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    try {
        [void]$p.Start()
    } catch {
        return [pscustomobject]@{
            Started = $false; ExitCode = -1; TimedOut = $false
            Stdout = ''; Stderr = $_.Exception.Message; Output = $_.Exception.Message
        }
    }
    try { $p.StandardInput.Close() } catch { }
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    $timedOut = $false
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        $timedOut = $true
        Stop-ProcessTree $p
    }
    [void]$outTask.Wait(10000)
    [void]$errTask.Wait(10000)
    $stdout = ''
    $stderr = ''
    if ($outTask.IsCompleted) { $stdout = $outTask.Result }
    if ($errTask.IsCompleted) { $stderr = $errTask.Result }
    $code = -1
    if ($p.HasExited) { $code = $p.ExitCode }
    return [pscustomobject]@{
        Started = $true; ExitCode = $code; TimedOut = $timedOut
        Stdout = $stdout; Stderr = $stderr; Output = ($stdout + $stderr)
    }
}

# --- Tool discovery ----------------------------------------------------------

function Find-Python {
    # Returns @{ Path; Prefix } for the first interpreter that really runs, or $null.
    # "python3" on Windows is often the Microsoft Store placeholder (it only prints a
    # hint and fails), so every candidate is probed. Order: python3, python, py -3.
    $candidates = @(
        @{ Name = 'python3'; Prefix = @() },
        @{ Name = 'python'; Prefix = @() },
        @{ Name = 'py'; Prefix = @('-3') }
    )
    foreach ($c in $candidates) {
        $found = @(Get-Command $c.Name -All -CommandType Application -ErrorAction SilentlyContinue)
        foreach ($cmd in $found) {
            $probeArgs = @($c.Prefix) + @('-c', 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)')
            $r = Invoke-Native -FilePath $cmd.Source -ArgumentList $probeArgs -TimeoutSec 30
            if ($r.Started -and -not $r.TimedOut -and $r.ExitCode -eq 0) {
                return [pscustomobject]@{ Path = $cmd.Source; Prefix = @($c.Prefix) }
            }
        }
    }
    return $null
}

function Find-GitBash {
    # Git for Windows' bash.exe. Deliberately never the WSL launcher in System32.
    $cands = New-Object System.Collections.ArrayList
    if ($env:CLAUDE_CODE_GIT_BASH_PATH) { [void]$cands.Add($env:CLAUDE_CODE_GIT_BASH_PATH) }
    $git = Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($git) {
        $dir = Split-Path -Parent $git.Source
        [void]$cands.Add((Join-Path $dir '..\bin\bash.exe'))
        [void]$cands.Add((Join-Path $dir '..\..\bin\bash.exe'))
    }
    foreach ($hive in @('HKLM:\SOFTWARE\GitForWindows', 'HKCU:\SOFTWARE\GitForWindows')) {
        try {
            $ip = (Get-ItemProperty -Path $hive -ErrorAction Stop).InstallPath
            if ($ip) { [void]$cands.Add((Join-Path $ip 'bin\bash.exe')) }
        } catch { }
    }
    foreach ($base in @($env:ProgramW6432, $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if ($base) { [void]$cands.Add((Join-Path $base 'Git\bin\bash.exe')) }
    }
    if ($env:LOCALAPPDATA) { [void]$cands.Add((Join-Path $env:LOCALAPPDATA 'Programs\Git\bin\bash.exe')) }
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) {
            return [System.IO.Path]::GetFullPath($c)
        }
    }
    return $null
}

function ConvertTo-ForwardSlash {
    # Git Bash accepts C:/Users/... for script paths; backslashes would be eaten.
    param([string]$Path)
    return ($Path -replace '\\', '/')
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function New-FileSymlink {
    # File symlink through the CreateSymbolicLink API with SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE
    # (0x2): it works without Administrator when Developer Mode is on (New-Item -ItemType SymbolicLink in
    # Windows PowerShell 5.1 does not use that flag). No cmd.exe involved, so there is no AutoRun, no
    # quoting problem with paths containing spaces, & or %. Returns @{ Ok; Output }.
    param([string]$Link, [string]$Target)
    if (-not ('AgentSync.NativeLink' -as [type])) {
        Add-Type -Namespace AgentSync -Name NativeLink -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
[return: MarshalAs(UnmanagedType.I1)]
public static extern bool CreateSymbolicLink(string lpSymlinkFileName, string lpTargetFileName, uint dwFlags);
'@
    }
    $ok = [AgentSync.NativeLink]::CreateSymbolicLink($Link, $Target, 2)
    $err = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    if (-not $ok -and $err -eq 87) {
        # ERROR_INVALID_PARAMETER: Windows older than 10 1703 does not know the unprivileged flag
        $ok = [AgentSync.NativeLink]::CreateSymbolicLink($Link, $Target, 0)
        $err = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    }
    if ($ok -and (Test-IsLink $Link)) {
        return [pscustomobject]@{ Ok = $true; Output = '' }
    }
    # 1314 = ERROR_PRIVILEGE_NOT_HELD (needs Administrator or Developer Mode), 183 = already exists
    return [pscustomobject]@{ Ok = $false; Output = ('CreateSymbolicLink error ' + $err) }
}

function Test-IsLink {
    # True for symlinks, junctions and other reparse points (also broken ones).
    param([string]$Path)
    try {
        $a = [System.IO.File]::GetAttributes($Path)
    } catch {
        return $false
    }
    return [bool]($a -band [System.IO.FileAttributes]::ReparsePoint)
}

# --- Hash stamps (change detection for the Task Scheduler watchers) ----------

function Get-FileSha256 {
    param([string]$Path)
    for ($i = 0; $i -lt 3; $i++) {
        try {
            return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
        } catch {
            Start-Sleep -Milliseconds 500   # briefly locked by Syncthing or an editor
        }
    }
    return $null
}

function Get-StampPath {
    param([string]$SyncDir, [string]$Name)
    return (Join-Path $SyncDir ('setup\logs\' + $Name + '.stamp'))
}

function Read-Stamp {
    param([string]$SyncDir, [string]$Name)
    $p = Get-StampPath $SyncDir $Name
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $null }
    return ([System.IO.File]::ReadAllText($p)).Trim()
}

function Write-Stamp {
    param([string]$SyncDir, [string]$Name, [string]$Value)
    $p = Get-StampPath $SyncDir $Name
    $dir = Split-Path -Parent $p
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [System.IO.File]::WriteAllText($p, $Value, (New-Object System.Text.UTF8Encoding($false)))
}

function Add-LogLine {
    # Append UTF-8 (no BOM) text to a log file, creating the folder when needed.
    param([string]$Path, [string]$Text)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [System.IO.File]::AppendAllText($Path, $Text + "`n", (New-Object System.Text.UTF8Encoding($false)))
}
