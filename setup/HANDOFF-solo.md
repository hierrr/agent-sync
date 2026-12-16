# solo 역할 기기 셋업 지시서 — Claude Code 에이전트용

이 문서는 **이 기기에서 실행되는 에이전트**가 수행한다. 스크립트가 작업을 하고,
에이전트는 실행·검증·사용자 안내를 담당한다. 시스템 개요는 README.md 참고.

solo는 단일 기기 모드다: 한 기기 안에서 여러 에이전트(Claude Code, Codex, Antigravity)의
메모리·설정 통합과 새벽 메모리 유지보수만 설치하고, Syncthing과 기기 간 동기화
구성은 설치하지 않는다.

## 셋업

1. `~/agent-sync` 확인 — 없으면:
   `git clone https://github.com/hierrr/agent-sync.git ~/agent-sync`
2. 실행: `chmod +x ~/agent-sync/setup/setup-machine.sh && ~/agent-sync/setup/setup-machine.sh --role solo`
3. 검증 (전부 확인):
   - `ls -la ~/.claude/` 에서 agents, skills, commands, CLAUDE.md 가 `~/agent-sync` 심링크인지
   - `jq '.hooks.SessionStart, .autoDreamEnabled' ~/.claude/settings.json` 이 훅과 true를 출력하는지
   - `launchctl list | grep agentsync` 에 settings-watch 와 merge 두 항목이 있는지
     (git-align·heal 항목은 없는 것이 정상)
   - 훅 파이프 테스트: 아무 git 저장소에서 `echo '{}' | ~/agent-sync/claude/hooks/ensure-automemory.sh`
     실행 후 그 저장소의 `.claude/settings.local.json` 에 autoMemoryDirectory 가 생겼는지
   - `[ -f ~/agent-sync/memory/_global/GLOBAL.md ] && echo OK` 가 OK를 출력하는지
     (전역 메모리 뼈대가 생성됐는지)
   - `git -C ~/agent-sync status --short` 출력이 비어 있는지 (셋업이 git 추적
     파일을 더럽히지 않음 — 기존 CLAUDE.md가 있던 기기 포함)
   - 셋업 전부터 쓰던 저장소가 있다면: 그 저장소에서 세션을 열거나 훅 파이프 테스트 후,
     `~/agent-sync/memory/<저장소명>/` 에 기존 `~/.claude/projects/<키>/memory/` 파일들이
     복사돼 있는지 (원본은 그대로 유지됨. 이관은 기기·저장소별 첫 1회만 —
     `~/.claude/agent-sync-migrated/` 에 표식이 이미 있으면 재복사하지 않는 게 정상)
   - `env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin /usr/bin/python3 ~/agent-sync/setup/merge-sync-conflicts.py --check-claude`
     가 claude 경로를 출력하는지 (launchd의 빈 PATH 환경에서 새벽 작업이 claude를 찾는지)
   - (codex 설치 기기만 해당) Codex 메모리 쓰기: 아무 git 저장소에서
     `codex sandbox -c 'sandbox_mode="workspace-write"' -- /bin/sh -c 'echo x > "$HOME/agent-sync/memory/.sbx-test" && echo CODEX_MEM_WRITE_OK; rm -f "$HOME/agent-sync/memory/.sbx-test"'`
     가 `CODEX_MEM_WRITE_OK`를 출력하는지 (모델 호출 없음). codex 미설치 기기는 건너뜀
   - (codex 설치 기기만 해당) `codex features list | grep '^memories '` 가 `false`인지 —
     agent-sync와 별개의 이중 메모리 방지. true면 바꾸지 말고 사용자에게 보고만
   - (Antigravity 설치 기기만 해당) `ls -l ~/.gemini/config/AGENTS.md` 가 `~/agent-sync/antigravity/AGENTS.md` 를 가리키고,
     `grep -c 'write_file(.*agent-sync/memory)' ~/.gemini/antigravity-cli/settings.json` 이 `1` 인지.
     Antigravity 미설치 기기는 건너뜀
   - 운영 전제 점검 (읽기 전용 — 결과를 사용자에게 보고, 변경은 사용자 결정):
     - `pmset -g custom | grep -E "^ *sleep"` — 04:30에 깨어 있으려면 sleep 0(또는
       pmset repeat 예약)이어야 함
     - `fdesetup status` 와 `sysadminctl -autologin status 2>&1 | tail -1` — 무인 재부팅
       복구(자동 로그인)는 FileVault가 켜져 있으면 불가(macOS 제약). FileVault 유지 시
       재부팅 뒤 수동 로그인 1회 필요
     - `stat -f %Su /dev/console` — 현재 로그인된 콘솔 사용자. 새벽 작업(launchd gui
       도메인)과 claude 인증(로그인 키체인)은 로그인 상태가 전제
4. **사용자에게 다음 형식으로 안내한다**:

   > 셋업과 검증이 끝났습니다. 이 기기는 단일 기기(solo) 모드입니다 — 에이전트 간
   > 메모리·설정 통합과 새벽 유지보수가 켜졌고, Syncthing·기기 간 동기화는 설치하지
   > 않았습니다. 나중에 기기를 추가하고 싶으시면 이 기기에서
   > `setup-machine.sh --role main` 을 실행하라고 지시해 주세요 — 기존 구성은
   > 그대로 유지되고 동기화 구성만 더해집니다.

## Windows 기기에서 수행할 때

위의 macOS 절차 대신 아래를 쓴다. Windows는 sub·solo만 지원한다 (README의 Windows 지원 절 참고).

**사전 확인** (하나라도 없으면 셋업이 아무것도 바꾸기 전에 중단하고 이유를 출력한다):
Git for Windows, Python 3, 그리고 파일 심볼릭 링크를 만들 수 있는 환경 — Windows 개발자 모드(관리자
권한 불필요, `CreateSymbolicLink` API 사용) 또는 관리자 권한 PowerShell. **기기에 화면 로그인 세션이 있어야 한다** —
예약 작업(04:30 포함)이 현재 사용자의 로그온 작업("로그온한 경우에만")이라 로그아웃 상태에서는 돌지 않는다.

1. `~/agent-sync` 확인 — 없으면 (CRLF 변환을 막기 위해 `core.autocrlf=false` 필수):
   `git clone -c core.autocrlf=false https://github.com/hierrr/agent-sync.git "$env:USERPROFILE\agent-sync"`
2. 실행:
   `powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\agent-sync\setup\setup-machine.ps1" -Role solo`
3. 검증 (PowerShell, 전부 확인):
   - `Get-ChildItem "$env:USERPROFILE\.claude" | Select-Object Name,LinkType,Target` 에서 agents,
     skills, commands 가 `Junction`, CLAUDE.md 가 `SymbolicLink` 이고 모두 `~\agent-sync` 를 가리키는지
   - `$s = Get-Content "$env:USERPROFILE\.claude\settings.json" -Raw -Encoding UTF8 | ConvertFrom-Json; $s.hooks.SessionStart; $s.autoDreamEnabled`
     가 훅과 True를 출력하는지
   - `Get-ScheduledTask -TaskPath '\agent-sync\' | Format-Table TaskName,State` 에 settings-watch 와
     nightly-merge 두 항목이 있는지 (git-align·syncthing 항목은 없는 것이 정상)
   - 훅 파이프 테스트 (Git Bash 창에서): 아무 git 저장소로 `cd` 한 뒤
     `echo '{}' | ~/agent-sync/claude/hooks/ensure-automemory.sh; cat .claude/settings.local.json`
     에 autoMemoryDirectory 가 생겼는지
   - `Test-Path "$env:USERPROFILE\agent-sync\memory\_global\GLOBAL.md"` 가 True인지 (전역 메모리 뼈대)
   - `git -C "$env:USERPROFILE\agent-sync" status --short` 출력이 비어 있는지
   - 셋업 전부터 쓰던 저장소가 있다면: 그 저장소에서 세션을 열거나 훅 파이프 테스트 후
     `~\agent-sync\memory\<저장소명>\` 에 기존 `~\.claude\projects\<키>\memory\` 파일들이 복사됐는지
     (키는 Windows 경로의 영숫자 외 문자를 `-` 로 바꾼 값. 이관은 첫 1회만)
   - (Antigravity 설치 기기만) `Get-Item "$env:USERPROFILE\.gemini\config\AGENTS.md" | Select-Object LinkType,Target` 가
     `~\agent-sync\antigravity\AGENTS.md` 를 가리키는 SymbolicLink 이고,
     `Select-String -Path "$env:USERPROFILE\.gemini\antigravity-cli\settings.json" -Pattern 'agent-sync.memory'` 가
     `write_file(...)` 규칙 1건을 보여주는지. 기존 지침 파일은 solo에서 제목을 달아 GLOBAL.md로 흡수되고
     `.premerge.bak`으로 보존된다. (Windows 경로 형식의 규칙이 Antigravity에서 인식되는지는 확인되지 않았다)
   - 새벽 작업이 claude를 찾는지: `python "$env:USERPROFILE\agent-sync\setup\merge-sync-conflicts.py" --check-claude`
     가 claude 경로를 출력하는지 (`python`이 Microsoft Store 안내용이면 `py -3` 사용)
   - (codex 설치 기기만) `Select-String -Path "$env:USERPROFILE\.codex\config.toml" -Pattern 'writable_roots'` 에
     `agent-sync\\memory` 경로가 있는지, `codex features list | Select-String '^memories '` 가 `false`인지.
     `[windows] sandbox = "elevated"` 등 기존 설정은 그대로여야 한다. (macOS용 `codex sandbox ... /bin/sh` 시험은 Windows에 없음)
   - 운영 전제 점검 (읽기 전용 — 결과를 사용자에게 보고, 변경은 사용자 결정): 04:30에 PC가 켜져
     있고 로그인된 상태여야 한다 (작업은 "로그온한 경우에만" 실행되며 PC를 깨우지 않는다).
     절전 설정 확인: `powercfg /query SCHEME_CURRENT SUB_SLEEP`. 놓친 실행은 다음에 가능해질 때
     보충된다 (`Get-ScheduledTaskInfo -TaskPath '\agent-sync\' -TaskName nightly-merge` 의
     LastRunTime·LastTaskResult 와 `setup\logs\merge.log` 로 확인)
4. **사용자에게 안내한다** (macOS 절차의 안내문과 같은 형식, "나중에 기기를 추가하고 싶으면"은
   "Windows는 main이 될 수 없으니 macOS 기기를 main으로 구성해야 한다"로 바꿔 전달).

## 주의

- `setup/` 안의 스크립트를 수정하지 않는다 (개선은 저장소에 커밋해 배포).
- `~/.claude/settings.json.pre-agent-sync.bak`, `*.premerge.bak` 은 롤백용 백업 — 지우지 말 것.
- 기존 `~/.claude/projects/*/memory/` 는 원본 보존용으로 건드리지 않는다.
- 문제가 생기면 임의로 우회하지 말고 증상 그대로 사용자에게 보고한다.
