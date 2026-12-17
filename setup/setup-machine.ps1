<#
.SYNOPSIS
    agent-sync 머신 셋업 (Windows) - idempotent: 여러 번 실행해도 안전합니다.

.DESCRIPTION
    setup-machine.sh(macOS)의 Windows 대응판입니다. Windows PowerShell 5.1과 PowerShell 7에서 동작합니다.

    사용법 (PowerShell):
      powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\agent-sync\setup\setup-machine.ps1" -Role sub -MainId <ID> [-MainAddress tcp://<ip>:22000]
      powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\agent-sync\setup\setup-machine.ps1" -Role solo

    지원 역할: sub, solo.
    미지원: -Role main, --accept, --enroll (main의 등록 창·수락은 macOS main에서만 합니다).

    요구사항: Git for Windows(Git Bash 포함), Python 3, 그리고 파일 심볼릭 링크를 만들 수 있는 환경
    (관리자 권한 PowerShell 또는 Windows 개발자 모드).

.PARAMETER Role
    sub  = 기존 클러스터에 합류 (Syncthing 설치·페어링 포함). -MainId 필요.
    solo = 단일 기기 (Syncthing 없이 에이전트 간 통합 + 새벽 유지보수만).

.PARAMETER MainId
    main 기기의 Syncthing 장치 ID (main 셋업이 출력한 값).

.PARAMETER MainAddress
    (선택) main의 고정 주소. 예: tcp://192.168.0.10:22000
    내부망에서 자동 발견(브로드캐스트)이 막혀 있을 때 지정합니다.

.PARAMETER SkipServices
    (시험용) 작업 스케줄러·방화벽·Syncthing 설치를 건너뜁니다. 파일·링크·설정 단계만 수행합니다.
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Role = '',
    [string]$MainId = '',
    [string]$MainAddress = '',
    [string]$Accept = '',
    [switch]$Enroll,
    [switch]$EnrollStop,
    [switch]$SkipServices,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest
)

# NOTE: keep this file saved as UTF-8 WITH BOM. Windows PowerShell 5.1 reads a BOM-less .ps1 as the
# ANSI code page (cp949), which garbles the Korean text and can even cause parse errors. Editors on
# macOS often drop the BOM silently -- check with: head -c3 setup-machine.ps1 | xxd  (expect efbbbf).
# win-common.ps1, win-watch.ps1 and win-hidden.vbs are ASCII-only on purpose and need no BOM.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# 출력이 파이프(ssh 등)로 나갈 때 한글이 깨지지 않게 한다. 대화형 콘솔은 그대로 둔다.
try {
    if ([Console]::IsOutputRedirected) {
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
        $OutputEncoding = [Console]::OutputEncoding
    }
} catch { }

. (Join-Path $PSScriptRoot 'win-common.ps1')

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sync = Join-Path $env:USERPROFILE 'agent-sync'
$SetupDir = Join-Path $Sync 'setup'
$ClaudeDir = Join-Path $env:USERPROFILE '.claude'
$CodexDir = Join-Path $env:USERPROFILE '.codex'
$TaskFolder = '\agent-sync\'
$GlobalMd = Join-Path $Sync 'memory\_global\GLOBAL.md'
$GeminiCliDir = Join-Path $env:USERPROFILE '.gemini\antigravity-cli'
$GeminiAgents = Join-Path $env:USERPROFILE '.gemini\config\AGENTS.md'

function Write-Info([string]$Message) { Write-Host $Message }
function Write-Warn([string]$Message) { Write-Host ("WARN: " + $Message) -ForegroundColor Yellow }
# Syncthing zip 을 받아 검증·추출해 두는 임시 폴더 (시스템을 바꾸기 전에 만들고, 종료 시 항상 지운다)
$script:StagingDir = $null
function Remove-StagingDir {
    if ($script:StagingDir) {
        Remove-Item -LiteralPath $script:StagingDir -Recurse -Force -ErrorAction SilentlyContinue
        $script:StagingDir = $null
    }
}
function Stop-Setup([string]$Message) {
    Remove-StagingDir
    [Console]::Error.WriteLine("ERROR: " + $Message)
    exit 1
}
# 예기치 못한 예외도 원시 스택 트레이스 대신 한 줄 안내로 끝낸다 (셋업은 idempotent 라 다시 실행하면 이어서 진행됨).
trap {
    Remove-StagingDir
    [Console]::Error.WriteLine("ERROR: 셋업 중 예기치 못한 오류: " + $_.Exception.Message)
    [Console]::Error.WriteLine("  (이미 적용된 단계는 그대로이며, 원인을 해결한 뒤 같은 명령을 다시 실행해도 안전합니다.)")
    exit 1
}

function Get-SyncthingArch {
    $a = $env:PROCESSOR_ARCHITEW6432
    if (-not $a) { $a = $env:PROCESSOR_ARCHITECTURE }
    switch ($a) {
        'AMD64' { return 'amd64' }
        'ARM64' { return 'arm64' }
        'x86' { return '386' }
        default { Stop-Setup "지원하지 않는 CPU 아키텍처: $a" }
    }
}

function Find-Syncthing {
    $own = Join-Path $env:LOCALAPPDATA 'Programs\Syncthing\syncthing.exe'
    if (Test-Path -LiteralPath $own -PathType Leaf) { return $own }
    $cmd = Get-Command syncthing.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-LatestSyncthingTag {
    # api.github.com 은 같은 공인 IP 의 비인증 요청이 시간당 60회로 제한돼 사무실 망에서 403 이 난다.
    # 웹 페이지 /releases/latest 의 리다이렉트(Location: .../releases/tag/<tag>)에서 태그를 읽는다.
    $req = [System.Net.HttpWebRequest]::Create('https://github.com/syncthing/syncthing/releases/latest')
    $req.AllowAutoRedirect = $false
    $req.Method = 'GET'
    $req.UserAgent = 'agent-sync-setup'
    $req.Timeout = 30000
    $resp = $null
    try {
        $resp = $req.GetResponse()
    } catch [System.Net.WebException] {
        $resp = $_.Exception.Response
        if (-not $resp) { throw }
    }
    $loc = ''
    try { $loc = [string]$resp.Headers['Location'] } finally { $resp.Close() }
    if ($loc -match '/releases/tag/(v\d+\.\d+\.\d+[^/?#]*)$') { return $Matches[1] }
    throw "최신 릴리스 태그를 읽지 못했습니다 (Location: '$loc')"
}

function New-SyncthingStage {
    # 공식 GitHub 릴리스의 windows zip 과 sha256 목록을 받아 전송 무결성을 확인하고 임시 폴더에 풀어 둔다.
    # (목록의 PGP 서명은 검증하지 않는다.) 시스템은 바꾸지 않는다 - 설치(복사)는 8단계에서 한다.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $headers = @{ 'User-Agent' = 'agent-sync-setup' }
    $tag = Get-LatestSyncthingTag
    $arch = Get-SyncthingArch
    $zipName = "syncthing-windows-$arch-$tag.zip"
    $baseUrl = "https://github.com/syncthing/syncthing/releases/download/$tag"
    $stage = Join-Path ([System.IO.Path]::GetTempPath()) ('agentsync-st-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    $script:StagingDir = $stage
    $zip = Join-Path $stage $zipName
    $sums = Join-Path $stage 'sha256sum.txt.asc'
    Write-Info "downloading Syncthing $tag ($arch)..."
    Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri "$baseUrl/$zipName" -OutFile $zip
    Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri "$baseUrl/sha256sum.txt.asc" -OutFile $sums

    $expected = $null
    foreach ($line in [System.IO.File]::ReadAllLines($sums)) {
        if ($line -match '^([0-9a-fA-F]{64})\s+\*?(\S+)\s*$' -and $Matches[2] -eq $zipName) { $expected = $Matches[1].ToLowerInvariant() }
    }
    if (-not $expected) { throw "sha256sum.txt.asc 에 $zipName 항목이 없습니다." }
    $actual = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) {
        throw "Syncthing zip 의 SHA-256 이 릴리스 목록과 다릅니다. 기대: $expected 실제: $actual"
    }
    Write-Info 'sha256 matches the release checksum list'

    $extract = Join-Path $stage 'x'
    Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
    $exe = Get-ChildItem -LiteralPath $extract -Recurse -Filter 'syncthing.exe' | Select-Object -First 1
    if (-not $exe) { throw 'zip 안에서 syncthing.exe 를 찾지 못했습니다.' }
    $out = Join-Path $stage 'out'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Copy-Item -LiteralPath $exe.FullName -Destination (Join-Path $out 'syncthing.exe') -Force
    $lic = Get-ChildItem -LiteralPath $exe.Directory.FullName -Filter 'LICENSE*' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($lic) { Copy-Item -LiteralPath $lic.FullName -Destination (Join-Path $out $lic.Name) -Force }
    return [pscustomobject]@{ Tag = $tag; Dir = $out }
}

# 기존 지침 파일(CLAUDE.md, Codex AGENTS.md, Antigravity AGENTS.md)을 링크로 바꾸기 전에 보존한다.
#  - solo: git 미추적인 GLOBAL.md 에 제목을 달아 흡수한다. git 추적 파일에는 절대 붙이지 않는다.
#  - sub: GLOBAL.md 에 아무것도 쓰지 않는다. 첫 동기화 전에 sub 가 GLOBAL.md 를 새로 만들면 main 의 것과
#    충돌하고 더 짧은 쪽이 이길 수 있다. .premerge.bak 만 남기고 첫 동기화 뒤 직접 병합하도록 안내한다.
$script:PendingAbsorb = @()
function Save-InstructionFile([string]$Label, [string]$File) {
    $bak = Get-FreeName "$File.premerge.bak"
    if ($Role -eq 'sub') {
        Move-Item -LiteralPath $File -Destination $bak
        $script:PendingAbsorb += $bak
        Write-Info "NOTE: 기존 ${Label}은 $bak 에 보존했습니다. 첫 동기화가 끝난 뒤(memory\_global\GLOBAL.md 가 내려온 뒤) 이 파일 내용을 GLOBAL.md 에 병합하세요."
    } else {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $GlobalMd) | Out-Null
        $existing = ([System.IO.File]::ReadAllText($File)) -replace "`r`n", "`n"
        $header = "`n## 셋업 시 흡수된 기존 $Label ($($env:COMPUTERNAME.ToLowerInvariant()), $(Get-Date -Format 'yyyy-MM-dd'))`n`n"
        [System.IO.File]::AppendAllText($GlobalMd, $header + $existing, $Utf8NoBom)
        Move-Item -LiteralPath $File -Destination $bak
    }
}
function Write-PendingAbsorb {
    if ($script:PendingAbsorb.Count -gt 0) {
        Write-Info ''
        Write-Info '[할 일] 첫 동기화가 끝난 뒤 아래 보존 파일의 내용을 memory\_global\GLOBAL.md 에 병합하세요 (sub 는 GLOBAL.md 를 직접 만들지 않습니다):'
        foreach ($f in $script:PendingAbsorb) { Write-Info "  - $f" }
        Write-Info ''
    }
}
function Set-FileLink([string]$Link, [string]$Target) {
    $r = New-FileSymlink $Link $Target
    if (-not $r.Ok) { Stop-Setup "파일 심볼릭 링크 생성 실패: $Link -> $Target`n$($r.Output)" }
}

# ---------------------------------------------------------------------------
# 인자 검사 - 미지원 기능은 아무것도 바꾸기 전에 명확히 거절한다
# ---------------------------------------------------------------------------
$unsupportedNote = 'Windows에서는 main 역할과 --accept/--enroll(등록 창·기기 수락)을 지원하지 않습니다. ' +
    'main은 macOS 기기에서 운영하고, Windows 기기는 -Role sub 또는 -Role solo 로 설정하세요.'
$restText = @($Rest | Where-Object { $_ }) -join ' '
if ($Accept -or $Enroll -or $EnrollStop -or ($restText -match '(^|\s)-{1,2}(accept|enroll|enroll-stop)\b')) {
    Stop-Setup $unsupportedNote
}
if ($restText) {
    Stop-Setup ("알 수 없는 인자: $restText (PowerShell에서는 -Role sub -MainId <ID> 형식을 씁니다)")
}
if ($Role -eq 'main') { Stop-Setup $unsupportedNote }
if ($Role -ne 'sub' -and $Role -ne 'solo') {
    Stop-Setup '사용법: -Role sub -MainId <ID> [-MainAddress tcp://<ip>:22000]  |  -Role solo'
}
if ($Role -eq 'sub') {
    if (-not $MainId) {
        Stop-Setup 'sub 역할은 -MainId <main의 장치 ID> 가 필요합니다 (main 셋업 출력 참고).'
    }
    $MainId = $MainId.Trim().ToUpperInvariant()
    if ($MainId -notmatch '^[A-Z2-7]{7}(-[A-Z2-7]{7}){7}$') {
        Stop-Setup "장치 ID 형식이 올바르지 않습니다 (XXXXXXX-XXXXXXX-... 8묶음이어야 함): $MainId"
    }
    if ($MainAddress -and $MainAddress -notmatch '^(tcp|quic)://\S+$') {
        Stop-Setup "-MainAddress 는 tcp://<ip>:22000 형식이어야 합니다: $MainAddress"
    }
}

# ---------------------------------------------------------------------------
# 사전 점검 - 여기서 하나라도 실패하면 아무것도 바뀌지 않은 채 중단한다
# ---------------------------------------------------------------------------
if (-not (Test-Path -LiteralPath (Join-Path $Sync 'claude') -PathType Container)) {
    Stop-Setup ("~/agent-sync 가 없습니다. 먼저 git clone 하세요:`n" +
        '  git clone -c core.autocrlf=false https://github.com/hierrr/agent-sync.git "$env:USERPROFILE\agent-sync"')
}
$expectedSetup = [System.IO.Path]::GetFullPath($SetupDir).TrimEnd('\')
$actualSetup = [System.IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')
if ($expectedSetup -ne $actualSetup) {
    Stop-Setup "이 스크립트는 $expectedSetup 에서 실행해야 합니다 (현재: $actualSetup). 훅과 설정이 ~/agent-sync 경로를 가정합니다."
}

$Py = Find-Python
if (-not $Py) {
    Stop-Setup ('실행 가능한 Python 3 를 찾지 못했습니다 (python3 / python / py -3 순서로 확인). ' +
        'Microsoft Store 안내용 python3.exe 는 실제 Python 이 아닙니다. python.org 에서 설치하세요.')
}
$GitBash = Find-GitBash
if (-not $GitBash) {
    Stop-Setup 'Git for Windows(Git Bash)를 찾지 못했습니다. 설치: https://gitforwindows.org  (Claude Code 훅도 Git Bash로 실행됩니다)'
}
if (-not (Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue)) {
    Stop-Setup 'git.exe 가 PATH 에 없습니다. Git for Windows 를 설치하거나 PATH 를 확인하세요.'
}

# 줄바꿈: CRLF 로 체크아웃된 셸·Python 스크립트는 Git Bash 에서 `set -euo pipefail\r` 처럼 깨지고,
# Syncthing 이 그 CRLF 파일을 다른 기기로 퍼뜨린다. 이미 그렇게 받은 경우 아무것도 바꾸기 전에 멈춘다.
$crCheck = @()
foreach ($pattern in @('setup\*.sh', 'setup\*.py', 'claude\hooks\*.sh', 'claude\settings.base.json')) {
    $crCheck += @(Get-ChildItem -Path (Join-Path $Sync $pattern) -File -ErrorAction SilentlyContinue)
}
foreach ($f in $crCheck) {
    if ([System.IO.File]::ReadAllBytes($f.FullName) -contains 13) {
        $rel = $f.FullName.Substring($Sync.Length).TrimStart('\')
        Stop-Setup ("$rel 에 CRLF 줄바꿈이 있습니다 (git autocrlf 때문). 셸 스크립트가 동작하지 않고 다른 기기로 전파됩니다.`n" +
            '  Syncthing 으로 아직 동기화하기 전이라면 폴더를 지우고 다시 받으세요: git clone -c core.autocrlf=false https://github.com/hierrr/agent-sync.git' + "`n" +
            '  이미 동기화 중인 폴더는 지우지 마세요 (삭제가 다른 기기로 전파됩니다). 다른 위치에 새로 clone 해 CRLF 없는 파일로 덮어쓰세요.')
    }
}
# core.autocrlf=true(Git for Windows 기본값)는 이후 git pull 때도 CRLF 를 만든다. 저장소의 .gitattributes(eol=lf)가
# 있으면 그것이 우선하므로 경고만 하고 아래에서 false 로 고친다. .gitattributes 가 없는 옛 checkout 이면 중단한다.
$GitExe = (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
$autocrlf = ''
if (Test-Path -LiteralPath (Join-Path $Sync '.git')) {
    $autocrlf = (Invoke-Native -FilePath $GitExe -ArgumentList @('-C', $Sync, 'config', '--get', 'core.autocrlf') -TimeoutSec 30).Stdout.Trim()
}
if ($autocrlf -eq 'true') {
    if (-not (Test-Path -LiteralPath (Join-Path $Sync '.gitattributes'))) {
        Stop-Setup ("이 저장소의 core.autocrlf=true 인데 .gitattributes 가 없어 이후 git pull 이 CRLF 파일을 만듭니다.`n" +
            '  최신 저장소를 -c core.autocrlf=false 로 다시 받은 뒤 실행하세요.')
    }
    Write-Warn 'core.autocrlf=true 입니다. .gitattributes(eol=lf)가 우선하지만 안전하게 false 로 바꿉니다.'
}

# 홈 경로: Git Bash 의 $HOME 은 HOME 환경변수가 있으면 그 값을 쓴다. USERPROFILE 과 다르면 훅(bash)과
# Python(~ 확장은 USERPROFILE)이 서로 다른 폴더를 가리킨다.
if ($env:HOME) {
    $homeFull = [System.IO.Path]::GetFullPath($env:HOME).TrimEnd('\')
    $profFull = [System.IO.Path]::GetFullPath($env:USERPROFILE).TrimEnd('\')
    if ($homeFull -ne $profFull) {
        Write-Warn "HOME 환경변수($env:HOME)가 USERPROFILE($env:USERPROFILE)과 다릅니다. 훅과 Python 이 서로 다른 홈을 볼 수 있습니다."
    }
}

# 파일 심볼릭 링크(CLAUDE.md, Codex·Antigravity AGENTS.md)는 관리자 권한 또는 개발자 모드가 필요하다. CreateSymbolicLink API
# (UNPRIVILEGED_CREATE 플래그, New-FileSymlink)는 개발자 모드에서 관리자 없이도 만들 수 있다. 만들 수 있는지 먼저 시험해 보고, 안 되면 아무것도 바꾸기 전에
# 안내와 함께 중단한다 (반쯤 적용된 상태 방지).
$ClaudeMd = Join-Path $ClaudeDir 'CLAUDE.md'
$AgentsMd = Join-Path $CodexDir 'AGENTS.md'
$hasGemini = Test-Path -LiteralPath $GeminiCliDir -PathType Container
$needFileLink = (-not (Test-IsLink $ClaudeMd)) -or
    ((Test-Path -LiteralPath $CodexDir) -and -not (Test-IsLink $AgentsMd)) -or
    ($hasGemini -and -not (Test-IsLink $GeminiAgents))
if ($needFileLink) {
    $probe = Join-Path ([System.IO.Path]::GetTempPath()) ('agentsync-linkprobe-' + [guid]::NewGuid().ToString('N'))
    $linkOk = $false
    $probeOut = ''
    try {
        New-Item -ItemType Directory -Force -Path $probe | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $probe 'target.txt'), 'x')
        $res = New-FileSymlink (Join-Path $probe 'link.txt') (Join-Path $probe 'target.txt')
        $linkOk = $res.Ok
        $probeOut = $res.Output
    } catch {
        $linkOk = $false
        $probeOut = $_.Exception.Message
    } finally {
        Remove-Item -LiteralPath $probe -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (-not $linkOk) {
        Stop-Setup ("파일 심볼릭 링크를 만들 수 없습니다. 아무것도 변경하지 않았습니다. ($probeOut)`n" +
            '  해결 방법 중 하나를 적용한 뒤 다시 실행하세요:' + "`n" +
            '  1. 설정 > 개인 정보 및 보안 > 개발자용 > 개발자 모드 켜기 (관리자 권한 없이도 됩니다)' + "`n" +
            '  2. 또는 PowerShell 을 "관리자 권한으로 실행" 한 뒤 이 스크립트를 실행')
    }
}

# Syncthing(sub): 새 설치가 필요하면 다운로드·SHA-256 확인·추출을 시스템을 바꾸기 전에 끝내 둔다. 네트워크가 막혀
# 있어도 정션·설정·예약 작업이 반쯤 적용된 채로 원시 예외로 끝나는 일이 없게 한다.
$ST = $null
$Staged = $null
if ($Role -eq 'sub' -and -not $SkipServices) {
    $ST = Find-Syncthing
    if (-not $ST) {
        try {
            $Staged = New-SyncthingStage
        } catch {
            Stop-Setup ("Syncthing 을 내려받거나 검증하지 못했습니다. 아무것도 변경하지 않았습니다.`n" +
                "  원인: " + $_.Exception.Message + "`n" +
                '  네트워크(github.com 접근)를 확인하고 다시 실행하거나, https://github.com/syncthing/syncthing/releases 에서' + "`n" +
                '  syncthing-windows-*.zip 을 받아 %LOCALAPPDATA%\Programs\Syncthing\syncthing.exe 로 두면 다시 실행할 때 그것을 재사용합니다.')
        }
    }
}

Write-Info "agent-sync Windows 셋업을 시작합니다 (role: $Role)"
Write-Info ("  Python: " + $Py.Path + $(if ($Py.Prefix.Count -gt 0) { ' ' + ($Py.Prefix -join ' ') } else { '' }))
Write-Info ("  Git Bash: $GitBash")

New-Item -ItemType Directory -Force -Path (Join-Path $SetupDir 'logs') | Out-Null
New-Item -ItemType Directory -Force -Path $ClaudeDir | Out-Null

function Get-FreeName([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $Path }
    for ($i = 1; $true; $i++) {
        $candidate = "$Path.$i"
        if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
}

function Copy-NoClobber([string]$Src, [string]$Dst) {
    # cp -an 대응: 목적지에 없는 파일만 복사하고 기존 파일은 절대 덮어쓰지 않는다.
    $srcFull = (Resolve-Path -LiteralPath $Src).ProviderPath.TrimEnd('\')
    Get-ChildItem -LiteralPath $srcFull -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
        $rel = $_.FullName.Substring($srcFull.Length).TrimStart('\')
        $target = Join-Path $Dst $rel
        if ($_.PSIsContainer) {
            if (-not (Test-Path -LiteralPath $target)) { New-Item -ItemType Directory -Force -Path $target | Out-Null }
        } elseif (-not (Test-Path -LiteralPath $target)) {
            $parent = Split-Path -Parent $target
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            Copy-Item -LiteralPath $_.FullName -Destination $target -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-Py([string[]]$Items, [int]$TimeoutSec = 120) {
    return Invoke-Native -FilePath $Py.Path -ArgumentList (@($Py.Prefix) + $Items) -TimeoutSec $TimeoutSec
}

# ---------------------------------------------------------------------------
# 1. ~/.claude 의 agents/skills/commands 를 동기화 폴더로 정션(디렉터리 링크)
#    (기존 내용은 동기화 폴더로 흡수한 뒤 .premerge.bak 으로 보존)
# ---------------------------------------------------------------------------
foreach ($d in @('agents', 'skills', 'commands')) {
    New-Item -ItemType Directory -Force -Path (Join-Path $Sync "claude\$d") | Out-Null
}
foreach ($d in @('agents', 'skills', 'commands')) {
    $target = Join-Path $ClaudeDir $d
    $dest = Join-Path $Sync "claude\$d"
    if (Test-IsLink $target) { continue }
    if (Test-Path -LiteralPath $target -PathType Container) {
        Copy-NoClobber $target $dest
        Move-Item -LiteralPath $target -Destination (Get-FreeName "$target.premerge.bak")
    } elseif (Test-Path -LiteralPath $target) {
        Stop-Setup "$target 가 폴더가 아닌 파일입니다. 확인 후 다시 실행하세요."
    }
    New-Item -ItemType Junction -Path $target -Value $dest | Out-Null
    Write-Info "linked ~/.claude/$d"
}

# ---------------------------------------------------------------------------
# 1.5. 전역 메모리 뼈대 - solo(클러스터의 유일한 기기)만. sub 는 동기화로 받는다 (만들면 충돌).
# ---------------------------------------------------------------------------
if ($Role -ne 'sub' -and -not (Test-Path -LiteralPath $GlobalMd)) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $GlobalMd) | Out-Null
    $skeleton = @(
        '# 전역 메모리',
        '',
        '모든 프로젝트·모든 세션에 적용되는 기억. 프로젝트 고유 사실은 `memory/<저장소명>/`에 둔다.',
        '',
        '## 사용자 성향',
        '',
        '## 도구·작업 방식 선호',
        '',
        '## 전역 피드백 (모든 프로젝트 공통)'
    ) -join "`n"
    [System.IO.File]::WriteAllText($GlobalMd, $skeleton + "`n", $Utf8NoBom)
    Write-Info 'created memory/_global/GLOBAL.md skeleton'
}

# ---------------------------------------------------------------------------
# 2. 전역 CLAUDE.md 심볼릭 링크. 기존 파일 내용은 git 추적 파일(claude/CLAUDE.md)이 아니라 git 미추적인
#    GLOBAL.md 로 흡수한다 - 추적 파일에 붙이면 작업 트리가 영구히 더러워져 git 정렬이 막힌다.
#    (sub 는 GLOBAL.md 를 건드리지 않고 .premerge.bak 만 남긴다 - Save-InstructionFile 참고)
# ---------------------------------------------------------------------------
if (-not (Test-IsLink $ClaudeMd)) {
    if (Test-Path -LiteralPath $ClaudeMd -PathType Leaf) {
        Save-InstructionFile '전역 지침' $ClaudeMd
    }
    Set-FileLink $ClaudeMd (Join-Path $Sync 'claude\CLAUDE.md')
    Write-Info 'linked ~/.claude/CLAUDE.md'
}

# ---------------------------------------------------------------------------
# 3. Codex 전역 지침 심볼릭 링크 + 메모리 폴더 쓰기 권한 (config.toml 의 writable_roots)
# ---------------------------------------------------------------------------
if (Test-Path -LiteralPath $CodexDir -PathType Container) {
    if (-not (Test-IsLink $AgentsMd)) {
        $repoAgents = Join-Path $Sync 'codex\AGENTS.md'
        if (Test-Path -LiteralPath $AgentsMd -PathType Leaf) {
            # 기존 내용은 git 추적 파일(codex/AGENTS.md)이 아니라 GLOBAL.md 로 흡수한다 (sub 는 보존만).
            Save-InstructionFile 'Codex 전역 지침' $AgentsMd
        }
        Set-FileLink $AgentsMd $repoAgents
        Write-Info 'linked ~/.codex/AGENTS.md'
    }
    $r = Invoke-Py @((Join-Path $SetupDir 'apply-codex-config.py'))
    Write-Info ($r.Output.TrimEnd())
}

# ---------------------------------------------------------------------------
# 3.5. Antigravity 전역 지침 링크 + 메모리 폴더 쓰기 허용 규칙 (%USERPROFILE%\.gemini\antigravity-cli 가 있을 때만).
#      기존 지침 파일은 2단계처럼 흡수한다 (sub 는 보존만). 규칙은 settings.json 의 permissions.allow.
# ---------------------------------------------------------------------------
if (Test-Path -LiteralPath $GeminiCliDir -PathType Container) {
    $geminiSource = Join-Path $Sync 'antigravity\AGENTS.md'
    if (-not (Test-IsLink $GeminiAgents)) {
        if (Test-Path -LiteralPath $GeminiAgents -PathType Leaf) {
            Save-InstructionFile 'Antigravity 전역 지침' $GeminiAgents
        }
        if ((Test-Path -LiteralPath $geminiSource -PathType Leaf) -and -not (Test-Path -LiteralPath $GeminiAgents)) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $GeminiAgents) | Out-Null
            Set-FileLink $GeminiAgents $geminiSource
            Write-Info 'linked ~/.gemini/config/AGENTS.md'
        }
    }
    $r = Invoke-Py @((Join-Path $SetupDir 'apply-antigravity-config.py'))
    Write-Info ($r.Output.TrimEnd())
}

# ---------------------------------------------------------------------------
# 4. 공유 base 설정을 이 머신의 ~/.claude/settings.json 에 병합
#    (SessionStart 훅 + autoDreamEnabled; permissions 등 머신 로컬 항목은 보존)
# ---------------------------------------------------------------------------
$r = Invoke-Py @((Join-Path $SetupDir 'apply-settings.py'))
if ($r.ExitCode -ne 0) {
    Stop-Setup ("apply-settings.py 실패 (exit $($r.ExitCode)):`n" + $r.Output)
}
Write-Info ($r.Output.TrimEnd())
$baseHash = Get-FileSha256 (Join-Path $Sync 'claude\settings.base.json')
if ($baseHash) { Write-Stamp $Sync 'settings-watch' $baseHash }

# 이 저장소에서 git 이 줄바꿈을 변환하지 않게 한다 (.gitattributes 가 이미 LF 를 강제하지만 이중 안전장치). .git/config 만 바뀐다.
if (Test-Path -LiteralPath (Join-Path $Sync '.git')) {
    [void](Invoke-Native -FilePath $GitExe -ArgumentList @('-C', $Sync, 'config', 'core.autocrlf', 'false') -TimeoutSec 30)
}

# ---------------------------------------------------------------------------
# 5. 작업 스케줄러 (launchd 대체). 모든 작업은 win-hidden.vbs 를 거쳐 창 없이 실행된다.
# ---------------------------------------------------------------------------
$UserName = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

function New-RepeatTrigger([int]$Minutes, [bool]$WithDuration) {
    $start = (Get-Date).AddMinutes(1)
    $interval = New-TimeSpan -Minutes $Minutes
    if ($WithDuration) {
        return New-ScheduledTaskTrigger -Once -At $start -RepetitionInterval $interval -RepetitionDuration (New-TimeSpan -Days 3650)
    }
    return New-ScheduledTaskTrigger -Once -At $start -RepetitionInterval $interval
}

function Register-AgentSyncTask {
    param(
        [string]$Name,
        [string]$Description,
        [string]$Program,
        [string[]]$ProgramArgs,
        [scriptblock]$MakeTriggers,
        [int]$TimeLimitMinutes = 0,
        [int]$RestartCount = 0
    )
    $wscript = Join-Path $env:SystemRoot 'System32\wscript.exe'
    $vbs = Join-Path $SetupDir 'win-hidden.vbs'
    $argStr = ConvertTo-ArgString (@('//B', '//Nologo', $vbs, $Program) + $ProgramArgs)
    $action = New-ScheduledTaskAction -Execute $wscript -Argument $argStr
    $setParams = @{
        AllowStartIfOnBatteries    = $true
        DontStopIfGoingOnBatteries = $true
        StartWhenAvailable         = $true
        MultipleInstances          = 'IgnoreNew'
        ExecutionTimeLimit         = (New-TimeSpan -Minutes $TimeLimitMinutes)
    }
    if ($RestartCount -gt 0) {
        $setParams['RestartCount'] = $RestartCount
        $setParams['RestartInterval'] = (New-TimeSpan -Minutes 1)
    }
    $settings = New-ScheduledTaskSettingsSet @setParams
    $principal = New-ScheduledTaskPrincipal -UserId $UserName -LogonType Interactive -RunLevel Limited
    # 반복 트리거의 기간을 생략하면 "무기한" 이다. 일부 환경에서 거부되면 기간을 명시해 재시도한다.
    $lastError = $null
    foreach ($withDuration in @($false, $true)) {
        try {
            $triggers = & $MakeTriggers $withDuration
            Register-ScheduledTask -TaskName $Name -TaskPath $TaskFolder -Action $action -Trigger $triggers `
                -Settings $settings -Principal $principal -Description $Description -Force | Out-Null
            return
        } catch {
            $lastError = $_
        }
    }
    throw $lastError
}

$PowerShellExe = 'powershell.exe'
$WatchScript = Join-Path $SetupDir 'win-watch.ps1'

function Get-WatchArgs([string]$Mode) {
    return @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $WatchScript, '-Mode', $Mode)
}

if (-not $SkipServices) {
    # settings.base.json 변경 시 apply-settings 재적용 (SHA-256 스탬프로 변경 시에만 실제 실행)
    Register-AgentSyncTask -Name 'settings-watch' `
        -Description 'agent-sync: re-apply claude/settings.base.json when it changed' `
        -Program $PowerShellExe -ProgramArgs (Get-WatchArgs 'settings') -TimeLimitMinutes 30 `
        -MakeTriggers {
            param($withDuration)
            @((New-ScheduledTaskTrigger -AtLogOn -User $UserName), (New-RepeatTrigger 5 $withDuration))
        }
    Write-Info 'registered scheduled task: settings-watch'
}

# ---------------------------------------------------------------------------
# 6. sub: pull 브로드캐스트 - post-merge 훅 + .last-pull 감시 작업
# ---------------------------------------------------------------------------
if ($Role -eq 'sub') {
    $hooksDir = Join-Path $Sync '.git\hooks'
    if (Test-Path -LiteralPath (Join-Path $Sync '.git') -PathType Container) {
        New-Item -ItemType Directory -Force -Path $hooksDir | Out-Null
        # bash 버전과 같은 내용. LF 줄바꿈·BOM 없음으로 써야 Git for Windows 의 sh 가 실행한다.
        $hook = @(
            '#!/bin/bash',
            '# agent-sync-managed -- setup-machine.sh overwrites this on every run.',
            '# Pull(merge) succeeded: stamp a sentinel Syncthing can propagate so every',
            "# other machine's git-align watcher knows to realign.",
            'date +%s > "$(git rev-parse --show-toplevel 2>/dev/null || echo .)/.last-pull"'
        ) -join "`n"
        [System.IO.File]::WriteAllText((Join-Path $hooksDir 'post-merge'), $hook + "`n", $Utf8NoBom)
        Write-Info 'installed post-merge git hook'
    } else {
        Write-Warn "$Sync\.git 이 없어 post-merge 훅을 설치하지 못했습니다 (git clone 으로 받은 저장소가 아닌가요?)."
    }

    if (-not $SkipServices) {
        Register-AgentSyncTask -Name 'git-align' `
            -Description 'agent-sync: align git to origin/main when .last-pull changed (pull broadcast)' `
            -Program $PowerShellExe -ProgramArgs (Get-WatchArgs 'align') -TimeLimitMinutes 30 `
            -MakeTriggers {
                param($withDuration)
                @((New-ScheduledTaskTrigger -AtLogOn -User $UserName), (New-RepeatTrigger 5 $withDuration))
            }
        Write-Info 'registered scheduled task: git-align'
    }
}

# 자가 복구 감시(syncthing-heal.py)는 Windows 에서 지원하지 않는다 (macOS 의 arp/ifconfig·경로에 의존).

# ---------------------------------------------------------------------------
# 7. solo: 새벽 4:30 메모리 유지보수 (git 정렬 -> 동기화 충돌 병합 -> dream 패스)
# ---------------------------------------------------------------------------
if ($Role -eq 'solo' -and -not $SkipServices) {
    Register-AgentSyncTask -Name 'nightly-merge' `
        -Description 'agent-sync: nightly memory maintenance (git align, conflict merge, dream pass)' `
        -Program $PowerShellExe -ProgramArgs (Get-WatchArgs 'nightly') -TimeLimitMinutes 0 `
        -MakeTriggers {
            param($withDuration)
            @(New-ScheduledTaskTrigger -Daily -At '04:30')
        }
    Write-Info 'registered scheduled task: nightly-merge (04:30, StartWhenAvailable)'
}

# ---------------------------------------------------------------------------
# solo: Syncthing 없이 여기서 종료
# ---------------------------------------------------------------------------
if ($Role -eq 'solo') {
    Write-Info ''
    Write-Info '=== 셋업 완료 (role: solo) ==='
    Write-Info '단일 기기 모드: Syncthing·기기 간 동기화 구성은 설치하지 않았습니다.'
    Write-Info 'Windows 에서는 main 역할을 지원하지 않으므로, 나중에 기기를 추가하려면 macOS 기기를 main 으로 구성하세요.'
    Write-Info '(04:30 작업은 PC 가 켜져 있고 로그인 상태여야 하며, 놓친 실행은 다음 로그인 때 보충됩니다.)'
    exit 0
}

# ---------------------------------------------------------------------------
# 8. sub: Syncthing 설치·자동 시작·방화벽·폴더 등록·내부망 전용·페어링
# ---------------------------------------------------------------------------
if ($SkipServices) {
    Write-Info ''
    Write-Info '=== 셋업 완료 (SkipServices: 작업 스케줄러·방화벽·Syncthing 은 건너뜀) ==='
    Write-PendingAbsorb
    exit 0
}

if ($ST) {
    Write-Info "using existing Syncthing: $ST"
} else {
    $installDir = Join-Path $env:LOCALAPPDATA 'Programs\Syncthing'
    New-Item -ItemType Directory -Force -Path $installDir | Out-Null
    Copy-Item -Path (Join-Path $Staged.Dir '*') -Destination $installDir -Force
    $ST = Join-Path $installDir 'syncthing.exe'
    Remove-StagingDir
    Write-Info "installed Syncthing $($Staged.Tag): $ST"
}

# 방화벽: syncthing.exe 프로그램 기준 인바운드 허용, 모든 프로필 (사무실 망이 Public 프로필로 잡힐 수 있다).
# 원격 주소는 같은 서브넷(LocalSubnet)으로 제한한다. 다른 서브넷의 main 은 이 규칙으로는 들어올 수 없으니
# (이 기기가 먼저 main 으로 연결하는 방향은 영향 없음) 그런 구성이면 규칙을 직접 넓히세요.
$fwName = 'agent-sync Syncthing'
$fwRule = Get-NetFirewallRule -DisplayName $fwName -ErrorAction SilentlyContinue
$fwOk = $false
if ($fwRule) {
    $app = $fwRule | Get-NetFirewallApplicationFilter
    $addr = $fwRule | Get-NetFirewallAddressFilter
    $fwOk = ($app.Program -eq $ST) -and ($fwRule.Enabled -eq 'True') -and ($fwRule.Action -eq 'Allow') -and
        ($fwRule.Profile -eq 'Any') -and (@($addr.RemoteAddress) -contains 'LocalSubnet')
}
if ($fwOk) {
    Write-Info 'firewall rule already ok'
} elseif (Test-IsAdmin) {
    if ($fwRule) { $fwRule | Remove-NetFirewallRule }
    New-NetFirewallRule -DisplayName $fwName -Direction Inbound -Action Allow -Program $ST -Profile Any -RemoteAddress LocalSubnet -Enabled True | Out-Null
    Write-Info 'added firewall rule (inbound allow, all profiles, local subnet only)'
} else {
    Write-Warn ('관리자 권한이 아니라 방화벽 규칙을 만들지 못했습니다. 관리자 PowerShell 에서 실행하세요:' + "`n" +
        "  New-NetFirewallRule -DisplayName '$fwName' -Direction Inbound -Action Allow -Program '$ST' -Profile Any -RemoteAddress LocalSubnet")
}

# 자동 시작: 로그온 작업(숨김). serve --no-console --no-browser (Syncthing v2 문서 기준).
# 숨김 실행이라 화면에 로그가 없으므로 --log-file 로 %LOCALAPPDATA%\Syncthing\syncthing.log 에 남긴다
# (v2.2.0 의 serve 옵션 --log-file=PATH. Windows 기본값도 같은 파일이지만 명시한다).
$stHome = Join-Path $env:LOCALAPPDATA 'Syncthing'
New-Item -ItemType Directory -Force -Path $stHome | Out-Null
Register-AgentSyncTask -Name 'syncthing' `
    -Description 'agent-sync: start Syncthing at logon (hidden)' `
    -Program $ST -ProgramArgs @('serve', '--no-console', '--no-browser', ('--log-file=' + (Join-Path $stHome 'syncthing.log'))) -TimeLimitMinutes 0 -RestartCount 3 `
    -MakeTriggers {
        param($withDuration)
        @(New-ScheduledTaskTrigger -AtLogOn -User $UserName)
    }
Write-Info 'registered scheduled task: syncthing (at logon)'

if (-not (Get-Process -Name syncthing -ErrorAction SilentlyContinue)) {
    Start-ScheduledTask -TaskName 'syncthing' -TaskPath $TaskFolder
    Write-Info 'started Syncthing'
}

function Invoke-ST([string[]]$Items, [int]$TimeoutSec = 60) {
    return Invoke-Native -FilePath $ST -ArgumentList (@('cli') + $Items) -TimeoutSec $TimeoutSec
}
function Get-Lines($Result) {
    return @(($Result.Stdout -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

# API 응답 대기 (첫 실행은 키 생성·DB 초기화로 느릴 수 있다)
$apiReady = $false
for ($i = 0; $i -lt 90; $i++) {
    $r = Invoke-ST @('show', 'system') 10
    if ($r.Started -and $r.ExitCode -eq 0) { $apiReady = $true; break }
    Start-Sleep -Seconds 2
}
if (-not $apiReady) {
    Write-Warn 'Syncthing API가 응답하지 않습니다. 페어링 단계는 수동 확인 필요.'
    Write-PendingAbsorb
    Write-Info "  시작 확인: Get-Process syncthing ;  작업 확인: Get-ScheduledTask -TaskPath '$TaskFolder'"
    exit 1
}

# 폴더 등록 + 버전 관리
if ((Get-Lines (Invoke-ST @('config', 'folders', 'list'))) -notcontains 'agent-sync') {
    $r = Invoke-ST @('config', 'folders', 'add', '--id', 'agent-sync', '--label', 'agent-sync', '--path', $Sync, '--ignore-perms')
    if ($r.ExitCode -ne 0) { Stop-Setup ("폴더 등록 실패:`n" + $r.Output) }
    Write-Info 'added Syncthing folder agent-sync'
}
[void](Invoke-ST @('config', 'folders', 'agent-sync', 'versioning', 'type', 'set', 'staggered'))
# 권한 무시: Windows가 확장자로 꾸민 권한이 macOS의 실행 권한을 덮어쓰지 않게
[void](Invoke-ST @('config', 'folders', 'agent-sync', 'ignore-perms', 'set', 'true'))

# 내부망 전용: 릴레이·글로벌 디스커버리·NAT 매핑을 끄고 LAN 디스커버리만 사용
[void](Invoke-ST @('config', 'options', 'relays-enabled', 'set', 'false'))
[void](Invoke-ST @('config', 'options', 'global-ann-enabled', 'set', 'false'))
[void](Invoke-ST @('config', 'options', 'natenabled', 'set', 'false'))
[void](Invoke-ST @('config', 'options', 'local-ann-enabled', 'set', 'true'))

$DeviceId = 'UNKNOWN'
$r = Invoke-ST @('show', 'system')
if ($r.ExitCode -eq 0) {
    try { $DeviceId = ($r.Stdout | ConvertFrom-Json).myID } catch { }
}

# main 기기 추가 (introducer + 폴더 자동 수락)
if ((Get-Lines (Invoke-ST @('config', 'devices', 'list'))) -notcontains $MainId) {
    $addArgs = @('config', 'devices', 'add', '--device-id', $MainId, '--name', 'main', '--introducer', '--auto-accept-folders')
    if ($MainAddress) { $addArgs += @('--addresses', 'dynamic', '--addresses', $MainAddress) }
    $r = Invoke-ST $addArgs
    if ($r.ExitCode -ne 0) { Stop-Setup ("main 기기 추가 실패:`n" + $r.Output) }
    Write-Info 'added main device'
} elseif ($MainAddress) {
    $r = Invoke-ST @('config', 'devices', $MainId, 'dump-json')
    $known = $false
    try { $known = @(($r.Stdout | ConvertFrom-Json).addresses) -contains $MainAddress } catch { }
    if (-not $known) {
        [void](Invoke-ST @('config', 'devices', $MainId, 'addresses', 'add', $MainAddress))
        Write-Info "added main address $MainAddress"
    }
}
if ((Get-Lines (Invoke-ST @('config', 'folders', 'agent-sync', 'devices', 'list'))) -notcontains $MainId) {
    [void](Invoke-ST @('config', 'folders', 'agent-sync', 'devices', 'add', '--device-id', $MainId))
}

Write-Info ''
Write-Info '=== 셋업 완료 (role: sub) ==='
Write-Info "이 기기의 장치 ID: $DeviceId"
Write-PendingAbsorb
Write-Info 'main의 등록 창이 열려 있으면 자동 수락됩니다 (최대 ~1분).'
Write-Info "확인: & '$ST' cli show connections"
Write-Info "연결이 안 되면 main에서 실행: ./setup-machine.sh --accept $DeviceId"
