# agent-sync

[English](README.md) · **한국어**

여러 대의 컴퓨터에서 LLM CLI 에이전트(Claude Code, Codex, Antigravity)를 쓰면 기기마다
메모리·설정이 따로 쌓입니다. agent-sync는 이를 `~/agent-sync` 폴더 하나로 모아
전 기기에 실시간 동기화합니다 — **어떤 기기에서 작업하든 에이전트가 같은 기억과
같은 설정으로 동작합니다.** 기기가 한 대라면 **solo 모드**로 동기화 없이
에이전트 간 통합만 쓸 수도 있습니다.

- **P2P, 내부망 전용** — 동기화는 [Syncthing](https://syncthing.net)이 담당합니다.
  클라우드 서버 없이 기기끼리 직접 암호화 통신하고, 외부 릴레이·글로벌 검색을 꺼서
  파일이 인터넷으로 나가지 않습니다. 모든 기기가 완전한 사본을 가지므로 특정
  기기가 꺼져 있어도 됩니다.
- **에이전트가 설치** — 셋업은 각 기기의 에이전트에게 지시서(`setup/HANDOFF-*.md`)를
  맡기는 방식입니다. 사람은 장치 ID를 전달하고 macOS 권한 팝업을 허용하는 것이
  전부입니다.
- **이 저장소는 뼈대만** — 스크립트와 공용 구성만 들어 있습니다. 메모리 내용과
  개인 커스텀(에이전트·스킬 정의)은 git에 포함되지 않으므로, clone해서 시작하면
  빈 상태에서 본인 기기들만의 독립 클러스터가 만들어집니다.

## 무엇이 동기화되나

| 항목 | 방식 |
|---|---|
| 프로젝트별 자동 메모리 | 세션 시작 훅이 각 git 저장소의 `.claude/settings.local.json`에 `autoMemoryDirectory`를 자동 생성 → 모든 기기가 같은 메모리 폴더 사용 |
| 전역 메모리 | `~/.claude/CLAUDE.md`(심링크)가 `memory/_global/GLOBAL.md`를 임포트 → 모든 프로젝트·모든 기기의 세션에 로드 |
| Claude Code 공유 설정 | `claude/settings.base.json`을 각 기기의 `~/.claude/settings.json`에 자동 병합 (기기 고유 항목은 보존) |
| 개인 에이전트·스킬·커맨드 | `~/.claude/agents` 등 심링크 — 기기 간 동기화, git 배포에는 미포함 |
| Codex 전역 지침 | `~/.codex/AGENTS.md` 심링크 — 같은 메모리 폴더를 읽고 쓰도록 안내하며, 셋업이 Codex 샌드박스 쓰기 권한(`writable_roots`)도 함께 설정 |
| Antigravity 전역 지침 | `~/.gemini/config/AGENTS.md` 심링크 — 같은 메모리 폴더를 읽고 쓰도록 안내하며, 셋업이 작업 폴더 밖 메모리 폴더 접근 권한(`permissions.allow`)도 함께 설정 |

참고: `autoMemoryDirectory`는 커밋된 `.claude/settings.json`에서는 보안상 무시되기
때문에, 훅이 기기마다 `settings.local.json`을 자동 생성하는 방식이 유일한 방법입니다.
프로젝트마다·기기마다 수동 설정할 일은 없습니다.

## 빠른 시작

### 첫 번째 기기 (main 역할)

그 기기의 에이전트에게:

> **"`https://github.com/hierrr/agent-sync.git` 을 `~/agent-sync`로 clone하고
> `setup/HANDOFF-main.md` 읽고 수행해"**

에이전트가 셋업·검증을 마치면 이 기기의 **장치 ID**를 보고하고, **60분짜리 신규
기기 등록 창**을 엽니다(이 시간 안에 셋업하는 기기는 자동 수락, 이후 자동 종료).

main은 클러스터의 허브 1대입니다(신규 기기 소개 + 새벽 유지보수 담당). 데이터
원본이라는 뜻은 아닙니다 — 모든 기기가 완전 사본을 가집니다.

### 기기 추가 (sub 역할)

추가할 각 기기의 에이전트에게 — `<MAIN_ID>` 자리에 위에서 보고받은 장치 ID:

> **"`~/agent-sync/setup/HANDOFF-sub.md` 읽고 수행해. main ID는 `<MAIN_ID>`"**

등록 창이 열려 있으면 이걸로 끝 — 자동 수락되어 약 1분 안에 동기화가 시작됩니다.
등록 창이 닫힌 뒤라면 sub 에이전트가 알려주는 장치 ID를 main 에이전트에게 전달해
수락시키면 됩니다 (*"장치 `YYY` 수락해줘"*).

### 단일 기기 (solo 역할)

기기가 한 대뿐이라면 — 여러 에이전트의 메모리·설정 통합만 필요하다면 —
Syncthing 없이 셋업할 수 있습니다. 그 기기의 에이전트에게:

> **"`https://github.com/hierrr/agent-sync.git` 을 `~/agent-sync`로 clone하고
> `setup/HANDOFF-solo.md` 읽고 수행해"**

새벽 메모리 유지보수(dream 패스)는 포함되고, Syncthing과 기기 간 동기화 구성만
빠집니다. 나중에 기기를 추가하려면 이 기기에서 `--role main`을 실행하세요 —
기존 구성은 그대로 유지되고 동기화 구성만 더해집니다.

에이전트 없이 직접 실행하려면:

```bash
git clone https://github.com/hierrr/agent-sync.git ~/agent-sync
chmod +x ~/agent-sync/setup/setup-machine.sh
~/agent-sync/setup/setup-machine.sh --role main                  # 첫 기기
~/agent-sync/setup/setup-machine.sh --role sub --main-id <ID>    # 추가 기기
~/agent-sync/setup/setup-machine.sh --role solo                  # 단일 기기 (동기화 없음)
~/agent-sync/setup/setup-machine.sh --accept <ID>                # main에서 나중 수락
~/agent-sync/setup/setup-machine.sh --enroll [분]                # 등록 창 재개방
```

## 사람이 하는 일 (전체 요약)

| 시점 | 할 일 |
|---|---|
| 첫 기기(main) | 에이전트에게 지시 → 보고받은 **main ID를 메모** |
| 단일 기기(solo) | 에이전트에게 지시 — ID 전달·팝업 없음 |
| 기기 추가(main 셋업 후 60분 이내) | 각 기기 에이전트에게 지시 (main ID 포함) |
| 기기 추가(나중에) | 위와 동일 + **sub ID를 main 에이전트에게 전달** |
| 각 기기 셋업 중(공통) | macOS **"Syncthing 로컬 네트워크 허용" 팝업 → 허용** 클릭 (기기당 1회) |
| Windows 기기 셋업 중 | PowerShell을 **관리자 권한**으로 실행(또는 개발자 모드 켜기) — macOS식 팝업은 없음 |
| 그 외 | 없음 — 페어링·수락·동기화 전부 자동 |

## 동작 방식

- **자동 메모리 연결**: Claude Code의 SessionStart 훅(`claude/hooks/ensure-automemory.sh`)이
  git 저장소를 열 때마다 그 저장소의 auto-memory 경로를 `~/agent-sync/memory/<저장소명>`
  으로 지정합니다. 저장소의 `.claude`는 git에 커밋되지 않게 로컬 exclude 처리됩니다.
  셋업 전부터 쓰던 기기의 기존 메모리(`~/.claude/projects/*/memory/`)는 저장소를
  열 때 파일 단위로 합류됩니다 — 원본 보존, 이미 있는 파일은 덮어쓰지 않음.
- **설정 병합**: `setup/apply-settings.py`가 `claude/settings.base.json`(공유)을 각 기기의
  `~/.claude/settings.json`에 병합합니다. permissions 등 기기 로컬 항목은 보존되고,
  base가 바뀌면 감시 launchd가 자동 재적용합니다.
- **전역 메모리 초기화**: 첫 기기(main·solo) 셋업이 `memory/_global/GLOBAL.md`
  뼈대를 만듭니다 (sub는 클러스터 동기화로 받음). 셋업 전부터 쓰던
  `~/.claude/CLAUDE.md`(또는 Codex·Antigravity 지침 파일)가 있으면 main·solo는 내용을 제목을 달아
  GLOBAL.md로 흡수하고 원본은 `.premerge.bak`으로 보존합니다 — git 추적 파일은 건드리지 않습니다.
  **sub는 GLOBAL.md에 쓰지 않습니다** (첫 동기화 전에 새로 만들면 main 것과 충돌하고 짧은 쪽이 이길 수
  있음). `.premerge.bak`만 남기고, 첫 동기화가 끝난 뒤 그 내용을 GLOBAL.md에 병합하라는 안내를 출력합니다.
- **Codex 연동**: `~/.codex/AGENTS.md` 심링크에 더해, `~/.codex/config.toml`의
  `[sandbox_workspace_write]`에 `writable_roots`로 `~/agent-sync/memory`를 추가합니다
  (Codex 샌드박스는 작업 폴더 밖 쓰기를 막아, 이 설정이 없으면 메모리 저장 지시가
  실패합니다). 내용을 바꿀 때만 최초 1회 `config.toml.pre-agent-sync.bak`으로
  백업하며, 확신할 수 없는 형태(여러 줄 배열 등)는 건드리지 않고 수동 추가를
  안내합니다. Codex 자체 메모리 기능(memories)은 꺼둔 상태 유지를 권장합니다 —
  켜면 agent-sync와 별개의 두 번째 메모리가 생깁니다.
- **Antigravity 연동**: `~/.gemini/config/AGENTS.md` 심링크에 더해,
  `~/.gemini/antigravity-cli/settings.json`의 `permissions.allow`에
  `write_file(<~/agent-sync/memory 절대경로>)`를 추가합니다 (Antigravity는 작업 폴더 밖
  쓰기를 승인 대상으로 보아, 이 규칙이 없으면 다른 저장소에서 연 세션의 메모리 저장이
  막히거나 매번 묻습니다). 내용을 바꿀 때만 최초 1회 `settings.json.pre-agent-sync.bak`으로
  백업하며, 확신할 수 없는 형태는 건드리지 않고 수동 추가를 안내합니다. 지침 파일 크기
  제한(24KB) 때문에 `GLOBAL.md`를 임포트하지 않고, 세션 시작 때 읽도록 지침에서
  안내합니다. Antigravity를 셋업 뒤에 설치한 기기는 다음 Claude Code 세션 시작 훅이
  연결을 보충합니다 (기존 지침 파일이 있으면 건드리지 않으므로 셋업을 다시 실행).
  Antigravity 자체 메모리 기능은 쓰지 않도록 지침에 명시했습니다 — `/config`에 Memory
  항목이 보이면 꺼둔 상태 유지를 권장합니다.
- **새벽 유지보수** (main·solo, 4:30): 먼저 저장소의 새 커밋을 받아오고(수정한 파일이나
  로컬 커밋이 있으면 건너뜀) sub에 정렬 신호를 보냅니다. 그다음 두 기기가 같은 파일을
  동시에 수정해 생긴 Syncthing 충돌을 병합하고 — 메모리 인덱스는 합집합, 에이전트·스킬 정의는
  headless LLM 호출로 병합(원본은 `setup/logs/conflict-archive/`에 보존) — 이어서
  **dream 패스**가 각 메모리 폴더를 큐레이션합니다: 중복·모순 사실 병합, 충돌
  리뷰 사본 통합, 상대 날짜의 절대화, 프로젝트 무관 사실의 `_global/GLOBAL.md`
  승격, `MEMORY.md` 인덱스 재구축. 실행 전 폴더 전체(GLOBAL.md 포함)를
  `setup/logs/dream-archive/`에 보관했다가 사후 점검 실패 시 원자적으로 복원하며,
  변경 없는 폴더는 건너뜁니다. 30일이 지난 보관 폴더는 실행 끝에 정리됩니다. Claude Code 내장 auto-dream의 잠금 파일 잔존
  버그도 청소합니다.
- **Syncthing은 메뉴바 앱으로 구동**: macOS 15+에서 로컬 네트워크 권한을 받을 수 있는
  방식이 앱뿐이기 때문입니다 — 백그라운드 서비스(brew services)는 권한을 받지 못해
  내부망 통신이 조용히 차단됩니다. `syncthing` 명령은 앱 내장 CLI를 가리키는 심링크로
  제공되며, 구버전 brew 패키지가 있으면 셋업이 자동 정리합니다.
- **보안**: 장치 인증은 Syncthing 인증서 지문(장치 ID)으로 이뤄지며 이 저장소에는
  어떤 기기 정보도 들어 있지 않습니다. 등록 창이 열린 60분 동안은 main의 장치 ID를
  아는 기기의 접속이 자동 수락되므로, 장치 ID는 신뢰하는 상대에게만 전달하세요.

## 요구 사항

- macOS, 또는 Windows 10/11 (**sub**·**solo** 역할만 — 아래 [Windows 지원](#windows-지원) 참고)
- Claude Code CLI (설치 방식 무관 — 네이티브 설치판·npm 전역·Homebrew 등 표준
  경로와 로그인 셸 PATH를 자동 탐색). 네이티브 설치판을 권장하며, npm 설치판은
  `claude install`로 전환할 수 있습니다.
- Homebrew (Syncthing 자동 설치용 — 수동 설치로 대체 가능. solo 모드는
  Syncthing을 쓰지 않으므로 불필요)

## 새벽 유지보수 기기(main·solo) 운영 전제

새벽 4:30 유지보수를 돌리는 기기는 다음 조건이 맞아야 실제로 실행됩니다.

1. 04:30에 깨어 있어야 합니다 — `pmset`으로 sleep 0 설정을 권장하고, 어렵다면
   wake 예약(`pmset repeat`)을 걸어 두세요.
2. 사용자 세션이 로그인된 상태여야 합니다 — 새벽 작업은 launchd 사용자(gui) 도메인에서
   돌고, claude 인증은 로그인 키체인을 전제로 합니다.
3. 무인 재부팅 복구를 원하면 자동 로그인이 필요한데, FileVault가 켜져 있으면
   자동 로그인이 불가능합니다(macOS 제약). FileVault 유지 시 재부팅 뒤 수동 로그인
   1회가 필요하며, FileVault 해제 여부는 기기별로 사용자가 결정할 일입니다.

## 운영

- **설정 변경**: `claude/settings.base.json` 수정 → 저장하면 Syncthing이 전파하고,
  각 기기의 감시 launchd가 자동 병합합니다.
- **역할 이전**: 새 기기에서 `--role main` 실행 + 기존 main의
  `com.palusomni.agentsync.merge` launchd 해제.
- **solo → 클러스터 전환**: 같은 기기에서 `--role main` 실행 — 기존 구성은
  유지되고 동기화 구성만 더해집니다. 이후 기기 추가는 위 빠른 시작과 동일.
- **git 이용 수칙**: 이 저장소는 배포·개선 공유용입니다. 변경사항을 받으려면
  아무 기기에서나 한 번만 pull하면 됩니다 — 파일 내용은 Syncthing으로 몇 초 안에
  다른 모든 기기에 전파되고, 각 기기의 git 상태도 자동으로 맞춰집니다(post-merge
  훅이 센티널 파일을 남기면 각 기기의 감시 에이전트가 이를 감지해 정렬하고,
  세션 시작 시 확인과 새벽 작업이 보조 안전장치로 동작), 다른 기기에서 수동으로
  `git reset`할 필요가 없습니다. pull하지 않아도 main·solo 기기는 새벽 유지보수 때
  새 커밋을 받아옵니다. 예약 작업이나 링크를 바꾸는 커밋은 받은 뒤 각 기기에서 셋업을
  다시 실행해야 적용됩니다. 다만 커밋은 여전히 관리 기기 한 대에서만,
  스크립트를 개선했을 때만 하세요.

## 문제 해결

**다른 기기에 파일이 안 넘어온다** — 페어링 상태를 확인하세요. 아무 기기에서:

```bash
syncthing cli config devices list    # 자기 ID 외에 상대 기기들이 보여야 함
syncthing cli config folders list    # agent-sync 폴더가 보여야 함
syncthing cli show connections       # connected: true 항목이 있어야 함
```

- 기기 목록은 맞는데 `connected: false`가 계속되면: 시스템 설정 > 개인정보 보호 및
  보안 > **로컬 네트워크**에 Syncthing이 허용돼 있는지, 두 기기가 같은 내부망에
  있는지 확인하세요 — 동기화가 내부망 전용이라 이 두 조건이 안 되면 연결이
  성립하지 않습니다.
- 기기 목록이 비어 있으면: sub에서 `--role sub --main-id <ID>`를 실행했는지 확인하고,
  main에서 그 기기를 수락하세요 (`--accept <sub의 장치 ID>`). 필요하면
  http://127.0.0.1:8384 (Syncthing GUI)에서 수동 조작도 가능합니다.

**세션이 예전 메모리를 본다** — 메모리는 세션 시작 시 로드됩니다. 다른 기기에서
방금 저장된 메모리는 새 세션부터 반영됩니다.

**케이블을 다시 연결해도 Wi-Fi를 사용한다** — 설치된 연결 감시는 5분 간격으로
썬더볼트 → 이더넷 → Wi-Fi 순으로 연결을 확인합니다. 연결 가능한 우선 경로를 발견하면
해당 기기 연결만 잠시 끊고 전환하며, 케이블이 빠지거나 전환에 실패하면 기존 설정으로
복구합니다. Wi-Fi 주소가 바뀌면 내부망에서 다시 찾습니다. 기기 주소는 설정과 자동 발견
결과에서 가져오며, 사용자가 일시 정지하거나 별도로 네트워크를 제한한 기기는 유지합니다.

공유되는 `setup/syncthing-heal.py` 수정은 감시가 설치된 다른 기기의 다음 실행부터
적용됩니다. 전환 전 설정은 각 기기의
`~/Library/Application Support/agent-sync/syncthing-heal.json`에 따로 보관되므로,
유선 우선 연결 중에는 이 파일을 지우지 마세요. 실행 중단 시 다음 감시에서 복구합니다.
`python3 setup/syncthing-heal.py --scan`은 설정을 바꾸지 않고 내부망을 진단합니다.

**셋업을 되돌리고 싶다** — 셋업이 만든 백업으로 복구합니다:
`~/.claude/settings.json.pre-agent-sync.bak`(설정),
`~/.claude/*.premerge.bak`(심링크 전 원본).

## Windows 지원

네이티브 Windows는 `setup/setup-machine.ps1`로 **sub**·**solo** 역할을 지원합니다
(Windows PowerShell 5.1 또는 PowerShell 7). bash 스크립트와 같은 단계를 수행하며,
launchd 자리를 작업 스케줄러가 대신합니다.

**요구 사항**

- [Git for Windows](https://gitforwindows.org) — Git Bash 포함. Claude Code가 훅을 이것으로
  실행하고, 예약 작업도 셸 스크립트를 이것으로 실행합니다.
- Python 3 (python.org 설치 프로그램). Microsoft Store의 `python3.exe` 안내용 파일은 실제
  Python이 아닙니다 — 스크립트는 실제로 실행되는 인터프리터(`python3`, `python`, `py -3` 순)를
  찾아 씁니다.
- 파일 심볼릭 링크를 만들 수 있는 권한: **개발자 모드**(설정 > 개인 정보 및 보안 > 개발자용)를 켜거나
  (관리자 권한 불필요 — 셋업이 `CreateSymbolicLink` API로 만듭니다) PowerShell을 **관리자 권한**으로 실행합니다.
  셋업이 가장 먼저 확인하고, 불가능하면 아무것도 바꾸기 전에 안내와 함께 중단합니다. (디렉터리 링크는
  정션이라 별도 권한이 필요 없습니다.) 아래 방화벽 규칙은 관리자 권한이 필요하며, 없으면 셋업이 명령을 출력합니다.
- 화면에 로그인된 세션: 모든 예약 작업과 Syncthing이 현재 사용자의 로그온 작업("로그온한 경우에만")으로
  실행됩니다.

**설치** (PowerShell. `-MainAddress`는 선택 — 내부망에서 자동 발견이 막힌 경우에 지정):

```powershell
git clone -c core.autocrlf=false https://github.com/hierrr/agent-sync.git "$env:USERPROFILE\agent-sync"
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\agent-sync\setup\setup-machine.ps1" -Role sub -MainId <MAIN_ID> [-MainAddress tcp://<ip>:22000]
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\agent-sync\setup\setup-machine.ps1" -Role solo
```

macOS와 마찬가지로 그 기기의 에이전트에게 `setup/HANDOFF-sub.md` / `HANDOFF-solo.md`를
수행시켜도 됩니다. 두 문서에 Windows용 명령과 검증 절차가 있습니다. 스크립트는 idempotent라
언제든 다시 실행해도 안전합니다.

| macOS | Windows |
|---|---|
| `setup-machine.sh` | `setup-machine.ps1` (`-Role sub` / `-Role solo`) |
| `~/.claude/{agents,skills,commands}` 심링크 | `~\agent-sync\claude\*` 로의 디렉터리 정션 |
| `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/config/AGENTS.md`(Antigravity) 심링크 | 파일 심볼릭 링크 (개발자 모드 또는 관리자 권한 필요). Antigravity는 `%USERPROFILE%\.gemini\antigravity-cli`가 있을 때만, `apply-antigravity-config.py`로 `permissions.allow` 규칙까지 |
| settings 감시 launchd | 작업 스케줄러 `\agent-sync\settings-watch` — 5분마다 확인, `settings.base.json`의 SHA-256이 바뀐 경우에만 재적용 |
| git-align 감시 launchd (sub) | 작업 스케줄러 `\agent-sync\git-align` — 5분마다 확인, `.last-pull`이 바뀐 경우에만 Git Bash로 `git-align.sh` 실행. `post-merge` 훅은 macOS와 동일하게 설치 |
| 새벽 4:30 launchd (solo) | 작업 스케줄러 `\agent-sync\nightly-merge` — 04:30, 놓친 실행은 가능해지는 때 보충 |
| Syncthing 메뉴바 앱 | 공식 릴리스 zip (최신 태그는 `github.com/.../releases/latest` 리다이렉트에서 읽어 API 한도 문제 없음). **시스템을 바꾸기 전에** 내려받아 zip의 SHA-256이 릴리스의 `sha256sum.txt.asc` 목록과 일치하는지 확인(전송 무결성만 확인 — 목록의 PGP 서명은 검증하지 않음) 후 `%LOCALAPPDATA%\Programs\Syncthing`에 설치, 로그온 시 작업 스케줄러(`\agent-sync\syncthing`, 로그 `%LOCALAPPDATA%\Syncthing\syncthing.log`)로 자동 시작, `syncthing.exe` 인바운드 방화벽 허용(모든 프로필, **같은 서브넷만** — 다른 서브넷의 main에 닿으려면 `Any`로 바꾸지 말고 주소를 **추가**: `Set-NetFirewallRule -DisplayName 'agent-sync Syncthing' -RemoteAddress LocalSubnet,<서브넷>`. 셋업을 다시 실행하면 `Any` 규칙은 `LocalSubnet`으로 되돌아갑니다), 폴더(**권한 무시** 켬 — 아래 참고 사항)·내부망 전용 옵션·main 페어링은 macOS와 동일 (이미 설치돼 있으면 재사용) |
| SessionStart 훅 (bash+python3) | 변경 없음 — Git Bash가 실행 |

모든 예약 작업은 `setup/win-hidden.vbs`(`wscript.exe //B`)를 거쳐 실행되므로 콘솔 창이
깜빡이지 않습니다. 로그는 macOS처럼 `setup/logs/`에 쌓입니다 (`settings-watch.log`,
`git-align.log`, `merge.log`, 실행기 오류는 `win-watch.log`).

**Windows에서 지원하지 않는 것**

- `-Role main`, `--accept`, `--enroll` — 등록 창 개방과 기기 수락은 macOS main에서 합니다.
  Windows 기기는 sub(또는 solo)만 될 수 있습니다.
- Syncthing 자가 복구 감시(`syncthing-heal.py`) — macOS 네트워크 도구에 의존합니다. Windows sub가
  IP 변경으로 main과 끊기면 `-MainAddress`를 지정해 셋업을 다시 실행(idempotent)하거나
  Syncthing GUI에서 주소를 고치세요.
- 새벽 작업은 04:30에 PC가 켜져 있고 로그인된 상태여야 합니다 (현재 사용자로 "로그온한 경우에만"
  실행되며, PC를 깨우지는 않습니다).

**Windows 참고 사항**

- 줄바꿈: `.gitattributes`가 `*.sh *.py *.json *.md *.plist *.ps1 *.vbs`에 LF를 강제하고, 나머지 텍스트
  파일도 정규화합니다 (`* text=auto eol=lf`).
  Git for Windows 기본값(`core.autocrlf=true`)이면 셸 스크립트가 CRLF로 체크아웃되어 Git Bash에서
  `set -euo pipefail^M`처럼 깨지고, Syncthing이 그 CRLF 파일을 macOS 기기들로 퍼뜨립니다 — 그래서
  clone 명령에 `-c core.autocrlf=false`를 넣었습니다. 셋업도 검사합니다: `.sh`·`.py`·
  `settings.base.json`에 CR이 있으면 아무것도 바꾸기 전에 중단하고(다른 위치에 `core.autocrlf=false`로
  다시 clone하세요. 이미 동기화 중인 폴더는 지우지 마세요), `core.autocrlf=true`인데
  `.gitattributes`가 없으면 중단하며, 그 외에는 저장소 `.git/config`의 `core.autocrlf`를 false로 바꿉니다.
- 인코딩: `setup-machine.ps1`은 **BOM 있는 UTF-8**로 저장합니다 (Windows PowerShell 5.1은 BOM 없는
  파일을 ANSI 코드페이지로 읽어 한글이 깨집니다). macOS에서 편집할 때 BOM이 지워지지 않게
  주의하세요 (`head -c3 setup/setup-machine.ps1 | xxd`가 `efbbbf`여야 함). 나머지 `.ps1`과
  `.vbs`는 ASCII 전용입니다. 셋업이 쓰는 파일(GLOBAL.md, 설정, 훅)은 **BOM 없는** UTF-8입니다.
- sub의 첫 동기화: 방금 clone한 sub가 main의 작업 트리와 처음 만납니다. main의 작업 트리가 origin과
  다르면(미커밋 변경) Syncthing이 `*.sync-conflict-*` 사본을 만들고, 수정 시각이 더 새로운 쪽(방금
  clone한 sub)이 이길 수 있습니다. 첫 연결 전에 main에서 먼저 커밋·push(sub에서 `git pull`)하거나,
  sub의 추적 파일을 main 작업 트리와 같게 맞추세요. 자동화하지 않습니다.
- 파일 권한: Windows에는 실행 권한 비트가 없어, Windows의 Syncthing은 처음 동기화하는 파일의 권한을
  확장자로 꾸며 보냅니다 (`.py`·`.vbs` 등 `PATHEXT` 확장자는 755, `.sh` 포함 나머지는 644). 방금 clone한
  sub의 수정 시각이 더 새로워 첫 동기화에서 macOS main이 그 권한을 받으면, `.sh` 스크립트의 실행 권한이
  빠져 이를 실행하는 SessionStart 훅이 실패하고 git은 작업 트리를 수정된 것으로 봅니다. 그 뒤에도
  Windows에서 다시 써진 `.py`·`.vbs`(git 정렬은 커밋이 건드린 파일을 모두 다시 씁니다)에는 실행 권한이
  붙습니다. 그래서 셋업은 Windows 쪽 폴더를 Syncthing의 **권한 무시(Ignore Permissions)** 로 만들고,
  이미 있는 폴더는 다시 실행할 때 켭니다. Windows 쪽에만 켜며, macOS 기기끼리는 권한을 그대로
  주고받습니다. 직접 챙길 것 두 가지:
  - 권한 무시를 켠 대가: Windows에서 실행 스크립트의 **내용**을 고치면 macOS 기기에서 실행 권한이
    빠집니다 (그 파일이 기본 권한으로 다시 써짐). macOS에서 고치거나, 고친 뒤 macOS에서 `chmod +x` 하세요.
  - Windows sub를 붙인 직후 main에서 `git status --short`를 확인하세요. `git diff --summary`에
    `mode change`가 보이면 각 파일을 옛 모드대로 `chmod` 하세요.
- Python 스크립트는 UTF-8을 명시해 읽고 씁니다 (Windows 기본 코드페이지로는 설정의 한글이 깨집니다).
- `git pull`은 macOS 기기에서 하는 것을 권장합니다. Windows에서 만든 파일은 실행 권한 비트가 없을 수 있어,
  Windows발 pull이 스크립트를 비실행 상태로 기록할 수 있습니다 (다른 기기는 Syncthing으로 받음).
- 되돌리기 (이 순서로, PowerShell):
  1. Syncthing 중지: `Stop-ScheduledTask -TaskPath '\agent-sync\' -TaskName syncthing; Get-Process syncthing -ErrorAction SilentlyContinue | Stop-Process`
  2. 작업 삭제: `Get-ScheduledTask -TaskPath '\agent-sync\' | Unregister-ScheduledTask -Confirm:$false`
  3. 방화벽 규칙 삭제 (관리자): `Remove-NetFirewallRule -DisplayName 'agent-sync Syncthing'`
  4. 링크는 **대상은 건드리지 않고** 제거: 정션은 `[System.IO.Directory]::Delete("$env:USERPROFILE\.claude\agents")`
     (비재귀 — 정션만 제거됨. `skills`, `commands`도 동일. 정션에 `Remove-Item -Recurse`는 금지), 파일 심링크는
     `Remove-Item "$env:USERPROFILE\.claude\CLAUDE.md"` (`.codex\AGENTS.md`, `.gemini\config\AGENTS.md`도 동일)
  5. 백업 복원: 각 `*.premerge.bak`의 이름을 되돌리고 `settings.json.pre-agent-sync.bak`을 `settings.json`에 복사
  더 쓰지 않으면 Syncthing 설치(`%LOCALAPPDATA%\Programs\Syncthing`)와 설정(`%LOCALAPPDATA%\Syncthing`)을 지워도 됩니다.

## 폴더 구조

```
~/agent-sync/
├── memory/                    # 자동 메모리 (Syncthing 전용, git 미포함)
│   ├── _global/GLOBAL.md      #   전역 메모리 — 모든 세션에 로드
│   └── <저장소명>/            #   프로젝트별 메모리 — 훅이 자동 지정
├── claude/
│   ├── CLAUDE.md              # 전역 지침 (~/.claude/CLAUDE.md 심링크 대상)
│   ├── agents|skills|commands/  # 개인 커스텀 (Syncthing 전용, git 미포함)
│   ├── hooks/ensure-automemory.sh
│   └── settings.base.json     # 공유 설정 (SessionStart 훅, autoDreamEnabled 등)
├── antigravity/AGENTS.md      # Antigravity 전역 지침
├── codex/AGENTS.md            # Codex 전역 지침
└── setup/                     # 셋업 스크립트(bash/launchd, PowerShell/작업 스케줄러), 에이전트용 지시서
```

## 라이선스

[MIT](LICENSE)
