# win-watch.ps1 -- Task Scheduler jobs of agent-sync on Windows (the launchd counterparts).
#
#   -Mode settings : re-apply claude\settings.base.json when its SHA-256 changed
#                    (launchd WatchPaths on settings.base.json)
#   -Mode align    : run git-align.sh (Git Bash) when .last-pull changed
#                    (launchd WatchPaths on .last-pull; sub role)
#   -Mode nightly  : run nightly.sh (Git Bash): git align + conflict merge + dream pass
#                    (launchd StartCalendarInterval 04:30; solo role)
#
# Started hidden through win-hidden.vbs by setup-machine.ps1 -- do not run it by
# hand unless debugging (-Force runs the settings/align job even when unchanged).
# ASCII only on purpose: Windows PowerShell 5.1 would misread non-ASCII characters in
# a BOM-less file.
param(
    [Parameter(Mandatory = $true)][ValidateSet('settings', 'align', 'nightly')][string]$Mode,
    [switch]$Force
)
$ErrorActionPreference = 'Stop'

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here 'win-common.ps1')
$syncDir = Split-Path -Parent $here
$logDir = Join-Path $syncDir 'setup\logs'
$watchLog = Join-Path $logDir 'win-watch.log'

function Get-Now { return (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') }

function Write-JobLog {
    param([string]$File, [string]$Text)
    $t = ($Text + '').TrimEnd()
    if ($t) { Add-LogLine -Path (Join-Path $logDir $File) -Text ((Get-Now) + ' ' + $t) }
}

try {
    switch ($Mode) {
        'settings' {
            $base = Join-Path $syncDir 'claude\settings.base.json'
            if (-not (Test-Path -LiteralPath $base)) { exit 0 }
            $hash = Get-FileSha256 $base
            if (-not $hash) { exit 0 }
            if (-not $Force -and (Read-Stamp $syncDir 'settings-watch') -eq $hash) { exit 0 }
            $py = Find-Python
            if (-not $py) {
                Write-JobLog 'win-watch.log' 'settings: no working python3 found'
                exit 1
            }
            $r = Invoke-Native -FilePath $py.Path `
                -ArgumentList (@($py.Prefix) + @((Join-Path $here 'apply-settings.py'))) -TimeoutSec 120
            Write-JobLog 'settings-watch.log' $r.Output
            if ($r.ExitCode -eq 0) {
                Write-Stamp $syncDir 'settings-watch' $hash
            } else {
                Write-JobLog 'win-watch.log' ('settings: apply-settings.py exit ' + $r.ExitCode)
            }
            exit $r.ExitCode
        }
        'align' {
            $sentinel = Join-Path $syncDir '.last-pull'
            $current = 'none'
            if (Test-Path -LiteralPath $sentinel -PathType Leaf) {
                $current = ([System.IO.File]::ReadAllText($sentinel)).Trim()
            }
            $stamp = Read-Stamp $syncDir 'git-align'
            if ($null -eq $stamp -and -not $Force) {
                # First look at the sentinel: just remember it (session start and the
                # nightly job also align git; launchd only fires on later changes too).
                Write-Stamp $syncDir 'git-align' $current
                exit 0
            }
            if (-not $Force -and $stamp -eq $current) { exit 0 }
            $bash = Find-GitBash
            if (-not $bash) {
                Write-JobLog 'win-watch.log' 'align: Git Bash (bash.exe) not found'
                exit 1
            }
            $script = ConvertTo-ForwardSlash (Join-Path $here 'git-align.sh')
            $r = Invoke-Native -FilePath $bash -ArgumentList @('-l', $script) -TimeoutSec 300
            Write-JobLog 'git-align.log' $r.Output
            Write-Stamp $syncDir 'git-align' $current
            exit 0
        }
        'nightly' {
            $bash = Find-GitBash
            if (-not $bash) {
                Write-JobLog 'win-watch.log' 'nightly: Git Bash (bash.exe) not found'
                exit 1
            }
            $script = ConvertTo-ForwardSlash (Join-Path $here 'nightly.sh')
            $r = Invoke-Native -FilePath $bash -ArgumentList @('-l', $script) -TimeoutSec 21600
            Write-JobLog 'merge.log' $r.Output
            if ($r.TimedOut) { Write-JobLog 'win-watch.log' 'nightly: timed out' }
            exit $r.ExitCode
        }
    }
} catch {
    try { Write-JobLog 'win-watch.log' ($Mode + ': ' + $_.Exception.Message) } catch { }
    exit 1
}
