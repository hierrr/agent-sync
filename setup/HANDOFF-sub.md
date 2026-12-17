# sub 역할 기기 셋업 지시서 — Claude Code 에이전트용

이 문서는 **이 기기에서 실행되는 에이전트**가 수행한다. 사용자 지시에 **main의
장치 ID**가 포함되어 있어야 한다 (없으면 작업 전에 사용자에게 요청할 것).
시스템 개요는 README.md 참고.

## 수행할 작업

1. `~/agent-sync` 확인 — 없으면:
   `git clone https://github.com/hierrr/agent-sync.git ~/agent-sync`
2. 실행: `chmod +x ~/agent-sync/setup/setup-machine.sh && ~/agent-sync/setup/setup-machine.sh --role sub --main-id <MAIN_ID>`
3. 검증 (전부 확인):
   - `ls -la ~/.claude/` 에서 agents, skills, commands, CLAUDE.md 가 `~/agent-sync` 심링크인지
   - `jq '.hooks.SessionStart, .autoDreamEnabled' ~/.claude/settings.json` 이 훅과 true를 출력하는지
   - `launchctl list | grep agentsync` 에 settings-watch 가 있는지 (merge 는 main 전용 — 없어야 정상)
   - 훅 파이프 테스트: 아무 git 저장소에서 `echo '{}' | ~/agent-sync/claude/hooks/ensure-automemory.sh`
     실행 후 그 저장소의 `.claude/settings.local.json` 에 autoMemoryDirectory 가 생겼는지
   - `syncthing cli config devices list` 에 main ID가 있는지
   - `[ -f ~/agent-sync/memory/_global/GLOBAL.md ] && echo OK` — sub는 GLOBAL.md를
     생성하지 않고 클러스터 동기화로 받는다. 동기화 완료 후 OK가 나오는지 (바로
     없으면 main과의 연결을 확인한 뒤 재확인)
   - `git -C ~/agent-sync status --short` 출력이 비어 있는지 (셋업이 git 추적
     파일을 더럽히지 않음 — 기존 CLAUDE.md가 있던 기기 포함)
   - 셋업 전부터 있던 지침 파일(`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`,
     `~/.gemini/config/AGENTS.md`)이 있었다면: sub는 GLOBAL.md에 쓰지 않고 `*.premerge.bak`으로만
     보존한다 (첫 동기화 전에 sub가 GLOBAL.md를 새로 만들면 main 것과 충돌하고 짧은 쪽이 이길 수
     있음). 셋업이 출력한 `[할 일]` 목록의 파일이 실제로 있는지 확인하고, **첫 동기화가 끝나
     GLOBAL.md가 내려온 뒤** 그 내용을 GLOBAL.md에 병합한다 (병합 전 내용을 사용자에게 요약해
     보여주고 중복·상충은 사용자 선택). 병합 후 `.premerge.bak`은 롤백용으로 둔다
   - 셋업 전부터 쓰던 저장소가 있다면: 그 저장소에서 세션을 열거나 훅 파이프 테스트 후,
     `~/agent-sync/memory/<저장소명>/` 에 기존 `~/.claude/projects/<키>/memory/` 파일들이
     복사돼 있는지 (원본은 그대로 유지됨. 이관은 기기·저장소별 첫 1회만 —
     `~/.claude/agent-sync-migrated/` 에 표식이 이미 있으면 재복사하지 않는 게 정상)
   - (codex 설치 기기만 해당) Codex 메모리 쓰기: 아무 git 저장소에서
     `codex sandbox -c 'sandbox_mode="workspace-write"' -- /bin/sh -c 'echo x > "$HOME/agent-sync/memory/.sbx-test" && echo CODEX_MEM_WRITE_OK; rm -f "$HOME/agent-sync/memory/.sbx-test"'`
     가 `CODEX_MEM_WRITE_OK`를 출력하는지 (모델 호출 없음). codex 미설치 기기는 건너뜀
   - (codex 설치 기기만 해당) `codex features list | grep '^memories '` 가 `false`인지 —
     agent-sync와 별개의 이중 메모리 방지. true면 바꾸지 말고 사용자에게 보고만
   - (Antigravity 설치 기기만 해당) `ls -l ~/.gemini/config/AGENTS.md` 가 `~/agent-sync/antigravity/AGENTS.md` 를 가리키고,
     `grep -c 'write_file(.*agent-sync/memory)' ~/.gemini/antigravity-cli/settings.json` 이 `1` 인지.
     Antigravity 미설치 기기는 건너뜀
4. **연결 확인** (main 등록 창이 열려 있으면 1~2분 내 자동 수락됨):
   `syncthing cli show connections` 에서 main이 connected 인지. 2분 정도 기다렸다
   재확인해도 된다.
5. **사용자에게 결과 안내**:
   - **연결됨**: "셋업 완료, main과 동기화가 시작됐습니다"라고 보고. 몇 분 뒤
     `~/agent-sync/memory/` 에 내용이 내려오는지도 확인해 함께 보고.
   - **연결 안 됨** (등록 창이 닫힌 경우 — 정상적인 상황): 다음 형식으로 안내한다
     (장치 ID는 스크립트 출력값):

     > 이 기기 구성은 끝났고 main의 수락만 남았습니다. 이 기기의 장치 ID는
     > `YYYYYYY-...` 입니다. main 기기의 에이전트에게
     > **"장치 `YYYYYYY-...` 수락해줘"** 라고 전달해 주세요.
     > 수락되면 자동으로 연결됩니다 (이 기기에서 더 할 일 없음).

6. **충돌 통합** (연결 후, 초기 동기화가 끝난 뒤):
   `find ~/agent-sync -name '*.sync-conflict-*' -not -path '*/.stversions/*'` 로 충돌 사본을 찾는다
   (`claude/` 뿐 아니라 `memory/` 와 git 추적 파일까지. 패턴에 점과 하이픈을 넣어 `setup/merge-sync-conflicts.py` 같은 일반 파일은 걸리지 않게 한다).
   - 없으면 넘어간다. (이름이 다른 파일은 Syncthing이 알아서 합집합으로 만들므로
     충돌이 아니다.)
   - 있으면 이 기기 에이전트가 각 쌍을 비교해 직접 통합한다: 표현·형식 수준의
     차이면 더 나은 쪽 기준으로 병합해 본파일에 쓰고 충돌 사본을 지운 뒤 무엇을
     어떻게 합쳤는지 보고한다. 역할·동작이 실제로 다르면 차이를 사용자에게
     요약해 보여주고 선택을 받아 반영한다.
   - `memory/` 아래 충돌은 main의 새벽 유지보수가 정리하지만(MEMORY.md는 합집합, 그 외는
     `-alt-N` 사본 + 검토 표시), 초기 동기화에서 생긴 것은 이 기기 에이전트가 내용을 비교해
     사용자에게 보고한다. git 추적 파일(`setup/`, `claude/settings.base.json` 등)에 충돌이 있으면
     main 작업 트리가 origin과 달랐다는 뜻이다 — 주의 절의 "초기 동기화 충돌 방지"를 따른다.
   - 여기서 놓친 `claude/` 충돌은 main의 새벽 유지보수가 AI 병합으로 정리하지만(원본은
     main의 `setup/logs/conflict-archive/`에 보존), 셋업 시점 정리가 우선이다.

## Windows 기기에서 수행할 때

위의 macOS 절차 1~4번 대신 아래 1~4번을 쓴다. 5번(사용자 안내)과 6번(충돌 통합)은 그대로 따른다
(충돌 사본 검색은 `Get-ChildItem -Recurse -Force "$env:USERPROFILE\agent-sync" -Filter '*.sync-conflict-*' | Where-Object { $_.FullName -notmatch '\\\.stversions\\' }` —
`claude\` 뿐 아니라 `memory\` 와 git 추적 파일까지).
Windows는 sub·solo만 지원하며 main 역할은 없다 (README의 Windows 지원 절 참고).

**사전 확인** (하나라도 없으면 셋업이 아무것도 바꾸기 전에 중단하고 이유를 출력한다):
Git for Windows, Python 3, 그리고 파일 심볼릭 링크를 만들 수 있는 환경 — Windows 개발자 모드(관리자
권한 불필요, `CreateSymbolicLink` API 사용) 또는 관리자 권한 PowerShell. Syncthing을 새로 설치해야 하면 그 다운로드·
SHA-256 확인도 이 사전 단계에서 끝낸다 (github.com 접근 필요). **기기에 화면 로그인 세션이 있어야 한다** —
예약 작업과 Syncthing이 현재 사용자의 로그온 작업("로그온한 경우에만")이라, 로그아웃·미로그인 상태에서는 동기화가 돌지 않는다.

1. `~/agent-sync` 확인 — 없으면 (CRLF 변환을 막기 위해 `core.autocrlf=false` 필수):
   `git clone -c core.autocrlf=false https://github.com/hierrr/agent-sync.git "$env:USERPROFILE\agent-sync"`
2. 실행 (장치 ID와 선택적 주소는 main 셋업 출력/사용자 지시에서):
   `powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\agent-sync\setup\setup-machine.ps1" -Role sub -MainId <MAIN_ID> [-MainAddress tcp://<ip>:22000]`
   - 미지원 인자(`-Role main`, `--accept`, `--enroll`)는 오류로 거절된다. `-MainAddress`는
     내부망 자동 발견이 막혀 연결이 안 될 때 main의 고정 주소로 지정한다.
3. 검증 (PowerShell, 전부 확인):
   - `Get-ChildItem "$env:USERPROFILE\.claude" | Select-Object Name,LinkType,Target` 에서 agents,
     skills, commands 가 `Junction`, CLAUDE.md 가 `SymbolicLink` 이고 모두 `~\agent-sync` 를 가리키는지
   - `$s = Get-Content "$env:USERPROFILE\.claude\settings.json" -Raw -Encoding UTF8 | ConvertFrom-Json; $s.hooks.SessionStart; $s.autoDreamEnabled`
     가 훅과 True를 출력하는지
   - `Get-ScheduledTask -TaskPath '\agent-sync\' | Format-Table TaskName,State` 에 settings-watch,
     git-align, syncthing 세 항목이 있는지 (nightly-merge 는 solo 전용 — 없어야 정상)
   - 훅 파이프 테스트 (Git Bash 창에서): 아무 git 저장소로 `cd` 한 뒤
     `echo '{}' | ~/agent-sync/claude/hooks/ensure-automemory.sh; cat .claude/settings.local.json`
     에 autoMemoryDirectory 가 생겼는지
   - `& "$env:LOCALAPPDATA\Programs\Syncthing\syncthing.exe" cli config devices list` 에 main ID가 있는지
     (기존 Syncthing을 재사용한 기기는 셋업 출력의 `using existing Syncthing:` 경로를 쓴다)
   - `Test-Path "$env:USERPROFILE\agent-sync\memory\_global\GLOBAL.md"` — sub는 GLOBAL.md를 만들지
     않고 클러스터 동기화로 받는다. 동기화 완료 후 True가 나오는지
   - 셋업 출력에 `[할 일]`(`*.premerge.bak` 목록)이 있었다면: 기존 `CLAUDE.md`·Codex·Antigravity 지침 파일이
     있던 기기다. sub는 GLOBAL.md에 쓰지 않았으니, **첫 동기화가 끝나 GLOBAL.md가 내려온 뒤** 그 파일들의
     내용을 GLOBAL.md에 병합한다 (macOS 절차의 같은 항목 참고)
   - (Antigravity 설치 기기만) `Get-Item "$env:USERPROFILE\.gemini\config\AGENTS.md" | Select-Object LinkType,Target` 가
     `~\agent-sync\antigravity\AGENTS.md` 를 가리키는 SymbolicLink 이고,
     `Select-String -Path "$env:USERPROFILE\.gemini\antigravity-cli\settings.json" -Pattern 'agent-sync.memory'` 가
     `write_file(...)` 규칙 1건을 보여주는지. 미설치 기기는 건너뜀. (Windows 경로 형식 `write_file(C:\Users\...\agent-sync\memory)` 가
     Antigravity에서 실제로 인식되는지는 확인되지 않았다 — 메모리 저장 시 승인을 계속 묻는지 사용자에게 확인)
   - `git -C "$env:USERPROFILE\agent-sync" status --short` 출력이 비어 있는지
   - 셋업 전부터 쓰던 저장소가 있다면: 그 저장소에서 세션을 열거나 훅 파이프 테스트 후
     `~\agent-sync\memory\<저장소명>\` 에 기존 `~\.claude\projects\<키>\memory\` 파일들이 복사됐는지
     (키는 Windows 경로의 영숫자 외 문자를 `-` 로 바꾼 값. 이관은 첫 1회만)
   - (codex 설치 기기만) `Select-String -Path "$env:USERPROFILE\.codex\config.toml" -Pattern 'writable_roots'` 에
     `agent-sync\\memory` 경로가 있는지, `codex features list | Select-String '^memories '` 가 `false`인지.
     `[windows] sandbox = "elevated"` 등 기존 설정은 그대로여야 한다. (macOS용 `codex sandbox ... /bin/sh` 시험은 Windows에 없음)
4. 연결 확인: `& "$env:LOCALAPPDATA\Programs\Syncthing\syncthing.exe" cli show connections` 에서 main이
   connected 인지 (main 등록 창이 열려 있으면 1~2분 내 자동 수락).

Windows에서만 알아둘 점:

- 셋업 중 macOS의 "로컬 네트워크" 팝업은 없다. 대신 방화벽 규칙(`agent-sync Syncthing`)은 관리자
  권한이 있어야 만들어진다 — 관리자가 아니면 셋업이 경고와 함께 수동 명령을 출력하니 사용자에게
  전달한다. 규칙이 없으면 Public 프로필로 잡힌 사무실 망에서 연결이 막힌다.
- 방화벽 규칙은 원격 주소를 **같은 서브넷(LocalSubnet)** 으로 제한한다. main이 다른 서브넷에 있으면 main 쪽에서
  이 기기로 들어오는 연결이 막히니, 규칙을 넓히거나 이 기기에서 main으로 나가는 연결(`-MainAddress`)에 의존한다.
  규칙을 넓힐 때는 `Any`로 바꾸지 말고 주소를 **추가**한다:
  `Set-NetFirewallRule -DisplayName 'agent-sync Syncthing' -RemoteAddress LocalSubnet,<서브넷>`
  (셋업을 다시 실행하면 `Any` 규칙은 `LocalSubnet`으로 되돌아가지만, `LocalSubnet`을 포함한 목록은 유지된다).
- Syncthing 로그: `%LOCALAPPDATA%\Syncthing\syncthing.log` (창 없이 실행되므로 문제 시 먼저 본다).
- `git pull`은 macOS 기기에서 하는 것을 권장한다. Windows에서 만든 파일은 실행 권한 비트가 없을 수 있다.
- Syncthing 폴더는 **권한 무시(ignorePerms)** 로 만들어진다(이미 있는 폴더는 셋업을 다시 실행할 때 켜진다).
  Windows의 Syncthing은 처음 동기화하는 파일의 실행 권한을 확장자로 꾸며 보내고(`.py`·`.vbs` 등 `PATHEXT`
  확장자는 755, `.sh` 포함 나머지는 644), 방금 clone한 sub의 수정 시각이 더 새로워 첫 동기화에서 macOS main의
  실행 권한이 뒤바뀌기 때문이다. 그 뒤에도 Windows에서 다시 써진 `.py`·`.vbs`에는 실행 권한이 붙는다.
- 권한 무시를 켠 대가: Windows에서 실행 스크립트의 **내용**을 고치면 macOS 쪽에서 실행 권한이 빠진다.
  macOS에서 고치거나, 고친 뒤 macOS에서 `chmod +x` 한다.
- sub를 붙인 직후 main에서 `git status --short`를 확인하도록 사용자에게 전달한다. `git diff --summary`에
  `mode change`가 보이면 각 파일을 옛 모드대로 `chmod` 한다.
- 자가 복구 감시(syncthing-heal)는 Windows 미지원이다. main의 IP가 바뀌어 끊기면
  `-MainAddress`를 넣어 셋업을 다시 실행한다.
- 예약 작업은 창 없이(`win-hidden.vbs`) 실행되며 로그는 `~\agent-sync\setup\logs\` 에 쌓인다.

## 주의

- **초기 동기화 충돌 방지 (특히 sub가 GitHub에서 막 clone한 경우)**: sub는 clone한 작업 트리를
  가진 채 main과 처음 동기화한다. main의 작업 트리에 origin과 다른(미커밋) 변경이 있으면 같은
  경로에 내용이 다른 파일이 양쪽에 생겨 Syncthing이 `*.sync-conflict-*` 사본을 만들고, 수정 시각이
  더 새로운 쪽(방금 clone한 sub)이 이길 수 있다. 연결 전에 사용자에게 확인하고 하나를 선택한다:
  1. main의 변경을 먼저 커밋·push한 뒤 sub에서 `git pull` — 두 작업 트리가 같아진 상태로 동기화 시작
  2. 아니면 sub의 추적 파일 내용을 main 작업 트리와 같게 맞춘 뒤(main의 파일을 복사 등) 동기화 시작
  자동화하지 않는다 — 어느 쪽이 맞는지는 사용자가 정한다. 이미 충돌 사본이 생겼다면 6번 절차로 통합한다.
- 셋업 중 macOS가 **"Syncthing이 로컬 네트워크 기기를 찾도록 허용" 팝업**을 띄우면
  사용자에게 허용을 요청할 것 — 허용 없이는 내부망 직결이 차단되어 동기화가 안 된다
  (동기화는 내부망 전용이라 릴레이 우회도 없음). 팝업을 놓쳤으면 시스템 설정 >
  개인정보 보호 및 보안 > 로컬 네트워크에서 Syncthing을 켠다.
- `setup/` 안의 스크립트를 수정하지 않는다 (전 기기가 동일 파일 공유).
- `~/.claude/settings.json.pre-agent-sync.bak`, `*.premerge.bak` 은 롤백용 백업 — 지우지 말 것.
- 문제가 생기면 임의로 우회하지 말고 증상 그대로 사용자에게 보고한다.
