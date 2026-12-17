# agent-sync

**English** · [한국어](README.ko.md)

Run LLM CLI agents (Claude Code, Codex, Antigravity) on more than one computer and each
machine accumulates its own memory and settings. agent-sync gathers all of it
into a single `~/agent-sync` folder and syncs it across every machine in real
time — **whichever machine you work on, your agent runs with the same memory
and the same configuration.** If you only have one machine, a **solo mode**
gives you the cross-agent unification without any syncing.

- **P2P, LAN-only** — sync is handled by [Syncthing](https://syncthing.net).
  Your machines talk to each other directly over encrypted connections with no
  cloud server; external relays and global discovery are disabled, so files
  never leave your network. Every machine holds a full copy, so any machine
  can be offline.
- **Your agent installs it** — setup is delegated to the agent on each machine
  via instruction documents (`setup/HANDOFF-*.md`). The human's job is passing
  along a device ID and approving the macOS permission popup.
- **This repo is a skeleton** — scripts and shared config only. Memory contents
  and personal customizations (agent/skill definitions) are not in git, so
  cloning gives you an empty, independent cluster of your own machines.

## What gets synced

| Item | How |
|---|---|
| Per-project auto-memory | A SessionStart hook writes `autoMemoryDirectory` into each git repo's `.claude/settings.local.json` → every machine uses the same memory folder |
| Global memory | `~/.claude/CLAUDE.md` (symlink) imports `memory/_global/GLOBAL.md` → loaded into every session on every machine |
| Shared Claude Code settings | `claude/settings.base.json` is auto-merged into each machine's `~/.claude/settings.json` (machine-specific entries preserved) |
| Personal agents · skills · commands | `~/.claude/agents` etc. are symlinks — synced across machines, not distributed via git |
| Codex global instructions | `~/.codex/AGENTS.md` symlink — points Codex at the same memory folder; setup also grants Codex's sandbox write access to it (`writable_roots`) |
| Antigravity global instructions | `~/.gemini/config/AGENTS.md` symlink — points Antigravity at the same memory folder; setup also grants it access to that folder outside the working folder (`permissions.allow`) |

Note: `autoMemoryDirectory` is ignored for security reasons when set in a
committed `.claude/settings.json`, so a hook generating `settings.local.json`
per machine is the only way this works. There is nothing to configure per
project or per machine.

## Quick start

### First machine (main role)

Tell the agent on that machine:

> **"Clone `https://github.com/hierrr/agent-sync.git` to `~/agent-sync`, read
> `setup/HANDOFF-main.md` and execute it."**

Once the agent finishes setup and verification, it reports this machine's
**device ID** and opens a **60-minute enrollment window** for new machines
(machines set up within this window are auto-accepted; it closes
automatically).

main is the cluster's single hub (it introduces new machines and runs nightly
maintenance). It is not the data origin — every machine keeps a full copy.

### Adding machines (sub role)

Tell the agent on each machine you add — with `<MAIN_ID>` replaced by the
device ID reported above:

> **"Read `~/agent-sync/setup/HANDOFF-sub.md` and execute it. The main ID is
> `<MAIN_ID>`."**

If the enrollment window is open, that's it — the machine is auto-accepted and
syncing starts within about a minute. If the window has closed, pass the
device ID reported by the sub agent to the main agent and have it accepted
(*"accept device `YYY`"*).

### Single machine (solo role)

If you only have one machine — and just want memory and settings unified
across your agents — you can set up without Syncthing. Tell the agent on that
machine:

> **"Clone `https://github.com/hierrr/agent-sync.git` to `~/agent-sync`, read
> `setup/HANDOFF-solo.md` and execute it."**

The nightly memory maintenance (dream pass) is included; only Syncthing and the
cross-machine sync pieces are left out. To add machines later, run
`--role main` on this machine — the existing setup is kept and the sync pieces
are layered on top.

To run it yourself without an agent:

```bash
git clone https://github.com/hierrr/agent-sync.git ~/agent-sync
chmod +x ~/agent-sync/setup/setup-machine.sh
~/agent-sync/setup/setup-machine.sh --role main                  # first machine
~/agent-sync/setup/setup-machine.sh --role sub --main-id <ID>    # additional machines
~/agent-sync/setup/setup-machine.sh --role solo                  # single machine (no sync)
~/agent-sync/setup/setup-machine.sh --accept <ID>                # accept later, on main
~/agent-sync/setup/setup-machine.sh --enroll [minutes]           # reopen enrollment window
```

## What the human does (complete list)

| When | Task |
|---|---|
| First machine (main) | Prompt the agent → **note the main ID** it reports |
| Single machine (solo) | Prompt the agent — no ID to pass, no popup |
| Adding machines (within 60 min of main setup) | Prompt each machine's agent (include the main ID) |
| Adding machines (later) | Same as above + **pass the sub's ID to the main agent** |
| During each machine's setup (all machines) | Click **Allow** on the macOS "Syncthing local network" popup (once per machine) |
| During a Windows machine's setup | Run PowerShell as Administrator (or enable Developer Mode) — no macOS-style popup; Windows may show a UAC prompt |
| Anything else | Nothing — pairing, acceptance, and sync are fully automatic |

## How it works

- **Auto-memory wiring**: Claude Code's SessionStart hook
  (`claude/hooks/ensure-automemory.sh`) points each git repo's auto-memory at
  `~/agent-sync/memory/<repo-name>` whenever you open it. The repo's `.claude`
  is kept out of git via a local exclude. Memory from before setup
  (`~/.claude/projects/*/memory/`) is merged in file by file when you open the
  repo, with originals preserved and existing files never overwritten.
- **Settings merge**: `setup/apply-settings.py` merges the shared
  `claude/settings.base.json` into each machine's `~/.claude/settings.json`.
  Machine-local entries such as permissions are preserved, and a watcher
  launchd re-applies automatically when the base changes.
- **Global memory bootstrap**: setup on the first machine (main or solo)
  creates a skeleton `memory/_global/GLOBAL.md` (sub machines receive it via
  cluster sync). If a `~/.claude/CLAUDE.md` (or Codex / Antigravity
  instruction file) existed before setup, on main/solo its content is absorbed
  into GLOBAL.md under a heading and the original is kept as `.premerge.bak` —
  git-tracked files are never touched. A **sub never writes GLOBAL.md** (a new
  one created before the first sync would conflict with main's, and the shorter
  copy can win): it only keeps the `.premerge.bak` and prints a reminder to merge
  that content into GLOBAL.md after the first sync.
- **Codex integration**: besides the `~/.codex/AGENTS.md` symlink, setup adds
  `~/agent-sync/memory` to `writable_roots` under `[sandbox_workspace_write]`
  in `~/.codex/config.toml` (Codex's sandbox blocks writes outside the working
  folder, so without this the memory-saving instruction fails). It backs up to
  `config.toml.pre-agent-sync.bak` once, only when it actually changes the file,
  and leaves shapes it can't edit safely (e.g. multi-line arrays) untouched,
  printing a manual-edit notice instead. Keep Codex's own memory feature
  (memories) turned off — enabling it creates a second memory separate from
  agent-sync.
- **Antigravity integration**: besides the `~/.gemini/config/AGENTS.md` symlink,
  setup adds `write_file(<absolute path of ~/agent-sync/memory>)` to
  `permissions.allow` in `~/.gemini/antigravity-cli/settings.json` (Antigravity
  treats writes outside the working folder as needing approval, so without this
  rule memory saving from a session opened in another repo is blocked or asks
  every time). It backs up to `settings.json.pre-agent-sync.bak` once, only when
  it actually changes the file, and leaves shapes it can't edit safely untouched,
  printing a manual-edit notice instead. Because of the instruction file size
  limit (24 KB), `GLOBAL.md` is not imported; the instructions tell the agent to
  read it at session start. On a machine where Antigravity was installed after
  setup, the next Claude Code session-start hook completes the link (an existing
  instruction file is left alone, so re-run setup). The instructions tell
  Antigravity not to use its own memory feature — if `/config` shows a Memory
  item, keep it turned off.
- **Nightly maintenance** (main and solo, 4:30 AM): first fast-forwards to new
  commits (skipped when a tracked file is modified or a local commit exists)
  and signals the subs to realign, next merges Syncthing
  conflicts caused by two machines editing the same file at once — memory
  indexes as a union, agent/skill definitions via a headless LLM call
  (originals preserved in `setup/logs/conflict-archive/`) — then runs a
  **dream pass**: a headless LLM call curates each memory directory in place,
  merging duplicate or contradictory facts, folding conflict review copies
  back in, converting relative dates to absolute, promoting project-agnostic
  facts to `_global/GLOBAL.md`, and rebuilding each `MEMORY.md` index. Every
  directory (including `GLOBAL.md`) is archived to `setup/logs/dream-archive/`
  first and restored atomically if the run fails its sanity guards; unchanged
  directories are skipped, and archive folders older than 30 days are pruned
  at the end of each run. Also cleans up a stale-lock-file bug in Claude
  Code's built-in auto-dream.
- **Syncthing runs as the menu bar app**: on macOS 15+ the app is the only
  form that can be granted Local Network permission — a background service
  (brew services) can't receive it, and LAN traffic gets silently blocked.
  The `syncthing` command is provided as a symlink to the app's built-in CLI,
  and setup automatically cleans up an old brew package if present.
- **Security**: device authentication uses Syncthing certificate fingerprints
  (device IDs), and this repository contains no device information. While the
  60-minute enrollment window is open, any machine that knows main's device ID
  is auto-accepted — share the device ID only with machines you trust.

## Requirements

- macOS, or Windows 10/11 for the **sub** and **solo** roles (see
  [Windows support](#windows-support) below)
- Claude Code CLI (any install method — native installer, global npm, Homebrew, etc.;
  standard locations and the login-shell PATH are searched automatically).
  The native installer is recommended; an npm install can be switched over
  with `claude install`.
- Homebrew (for automatic Syncthing install — manual install works too; not
  needed in solo mode, which doesn't use Syncthing)

## Nightly-maintenance machine (main, solo) prerequisites

The machine that runs the 4:30 AM maintenance only works if these hold:

1. It must be awake at 04:30 — setting `pmset` sleep to 0 is recommended, or
   schedule a wake (`pmset repeat`).
2. A user session must stay logged in — the nightly job runs in the launchd
   user (gui) domain, and claude authentication relies on the login keychain.
3. Unattended recovery after a reboot needs auto-login, which is impossible
   while FileVault is on (a macOS restriction). With FileVault kept on, one
   manual login is needed after each reboot; whether to turn FileVault off is
   the user's per-machine decision.

## Operations

- **Changing settings**: edit `claude/settings.base.json` → on save, Syncthing
  propagates it and each machine's watcher launchd merges it automatically.
- **Moving the main role**: run `--role main` on the new machine + unload the
  old main's `com.palusomni.agentsync.merge` launchd.
- **Converting solo → cluster**: run `--role main` on the same machine — the
  existing setup is kept and the sync pieces are layered on top. Adding
  machines afterwards works exactly as in Quick start above.
- **Git usage**: this repository is for distribution and sharing improvements.
  To pick up a change, pull once on any machine — file content reaches every
  other machine within seconds via Syncthing, and each machine's own git state
  aligns to it automatically (a post-merge hook broadcasts a sentinel that
  triggers a watcher on every machine, with a session-start check and the
  nightly job as fallbacks), so there's no manual `git reset` to run on the
  other machines. Even without a pull, main and solo machines fast-forward to
  new commits during nightly maintenance. A commit that changes scheduled jobs
  or links takes effect only after re-running setup on each machine. Still
  commit only from one managed machine, and only when you've improved the
  scripts.

## Troubleshooting

**Files don't show up on another machine** — check pairing. On any machine:

```bash
syncthing cli config devices list    # should list the other machines besides your own ID
syncthing cli config folders list    # should list the agent-sync folder
syncthing cli show connections       # should show entries with connected: true
```

- Device list is correct but `connected: false` persists: check that Syncthing
  is allowed under System Settings > Privacy & Security > **Local Network**,
  and that both machines are on the same LAN — sync is LAN-only, so without
  both of these no connection can be established.
- Device list is empty: check that you ran `--role sub --main-id <ID>` on the
  sub, and accept that machine on main (`--accept <sub's device ID>`). If
  needed, you can also operate manually at http://127.0.0.1:8384 (Syncthing
  GUI).

**A session sees stale memory** — memory is loaded at session start. Memory
just saved on another machine appears from the next session on.

**Wi-Fi remains in use after reconnecting a cable** — the installed connection
watch checks every five minutes, preferring Thunderbolt, then Ethernet, then
Wi-Fi. It briefly reconnects only the affected device when a preferred path is
reachable, restoring the previous settings if the cable is removed or the
switch fails. Changed Wi-Fi addresses are rediscovered on the LAN. Peer addresses
come from existing settings and discovery; paused devices and custom network
restrictions are respected.

Updates to the shared `setup/syncthing-heal.py` take effect on the next run on
each machine with the watch installed. Recovery settings stay local in
`~/Library/Application Support/agent-sync/syncthing-heal.json`; keep this file
while a preferred connection is managed. Interrupted changes are recovered on
the next run. `python3 setup/syncthing-heal.py --scan` diagnoses the LAN without
changing Syncthing settings.

**Undoing the setup** — restore from the backups the setup created:
`~/.claude/settings.json.pre-agent-sync.bak` (settings),
`~/.claude/*.premerge.bak` (pre-symlink originals).

## Windows support

Native Windows is supported for the **sub** and **solo** roles through
`setup/setup-machine.ps1` (Windows PowerShell 5.1 or PowerShell 7). It does the
same steps as the bash script, with Task Scheduler in place of launchd.

**Requirements**

- [Git for Windows](https://gitforwindows.org) — provides Git Bash. Claude Code
  runs its hooks with it, and the scheduled jobs run the shell scripts with it.
- Python 3 (python.org installer). The Microsoft Store `python3.exe`
  placeholder does not count — the scripts probe for an interpreter that
  really runs (`python3`, `python`, then `py -3`).
- Permission to create file symlinks: turn on **Developer Mode** (Settings >
  Privacy & security > For developers — no Administrator needed, setup creates
  the links with the `CreateSymbolicLink` API), or run PowerShell **as Administrator**.
  Setup checks this first and stops before changing anything if it can't.
  (Directory links use junctions and need no special permission.) The firewall
  rule below still needs Administrator; without it setup prints the command.
- A logged-in desktop session: all scheduled jobs and Syncthing run as logon
  tasks of the current user ("only when logged on").

**Install** (PowerShell; `-MainAddress` is optional — use it when automatic LAN
discovery is blocked on your network):

```powershell
git clone -c core.autocrlf=false https://github.com/hierrr/agent-sync.git "$env:USERPROFILE\agent-sync"
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\agent-sync\setup\setup-machine.ps1" -Role sub -MainId <MAIN_ID> [-MainAddress tcp://<ip>:22000]
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\agent-sync\setup\setup-machine.ps1" -Role solo
```

As on macOS you can also hand `setup/HANDOFF-sub.md` / `HANDOFF-solo.md` to the
agent on that machine; each has a Windows section with the commands and
verification steps. The script is idempotent and can be re-run at any time.

| macOS | Windows |
|---|---|
| `setup-machine.sh` | `setup-machine.ps1` (`-Role sub` / `-Role solo`) |
| `~/.claude/{agents,skills,commands}` symlinks | directory junctions into `~\agent-sync\claude\*` |
| `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/config/AGENTS.md` (Antigravity) symlinks | file symlinks (need Developer Mode or Administrator); Antigravity only when `%USERPROFILE%\.gemini\antigravity-cli` exists, plus its `permissions.allow` rule via `apply-antigravity-config.py` |
| settings watcher launchd | Task Scheduler `\agent-sync\settings-watch` — every 5 min, re-applies only when the SHA-256 of `settings.base.json` changed |
| git-align watcher launchd (sub) | Task Scheduler `\agent-sync\git-align` — every 5 min, runs `git-align.sh` in Git Bash only when `.last-pull` changed; `post-merge` hook installed as on macOS |
| nightly 04:30 launchd (solo) | Task Scheduler `\agent-sync\nightly-merge` — 04:30, catches up after a missed run |
| Syncthing menu bar app | official release zip (latest tag read from the `github.com/.../releases/latest` redirect — no API rate limit), downloaded and checked **before** anything is changed: the zip's SHA-256 must match the release's `sha256sum.txt.asc` list (transfer integrity only — the list's PGP signature is not verified); installed to `%LOCALAPPDATA%\Programs\Syncthing`; starts at logon through Task Scheduler (`\agent-sync\syncthing`, log: `%LOCALAPPDATA%\Syncthing\syncthing.log`); inbound firewall rule for `syncthing.exe` on all profiles, **local subnet only** (to reach a main on another subnet **add** its address: `Set-NetFirewallRule -DisplayName 'agent-sync Syncthing' -RemoteAddress LocalSubnet,<subnet>` — do not set `Any`; re-running setup resets an `Any` rule back to `LocalSubnet`); same folder (with **Ignore Permissions** on — see the notes below), LAN-only options and main pairing as macOS (an existing install is reused) |
| SessionStart hooks (bash + python3) | unchanged — run by Git Bash |

All scheduled jobs start through `setup/win-hidden.vbs` (`wscript.exe //B`), so
no console window flashes. Their logs go to `setup/logs/` like on macOS
(`settings-watch.log`, `git-align.log`, `merge.log`, plus `win-watch.log` for
runner errors).

**Not supported on Windows**

- `-Role main`, `--accept`, `--enroll` — the enrollment window and accepting
  devices are done on a macOS main. A Windows machine can only be a sub (or
  solo).
- The Syncthing self-healing watcher (`syncthing-heal.py`) — it depends on
  macOS network tools. If a Windows sub loses its main after an IP change, pass
  `-MainAddress` again (setup is idempotent) or fix the address in the Syncthing GUI.
- The nightly job needs the PC awake at 04:30 with a logged-in session (the task
  runs as the current user, "only when logged on"); it does not wake the PC.

**Windows-specific notes**

- Line endings: `.gitattributes` forces LF for `*.sh *.py *.json *.md *.plist
  *.ps1 *.vbs` and normalizes every other text file (`* text=auto eol=lf`). Git for Windows' default `core.autocrlf=true` would check shell
  scripts out as CRLF (`set -euo pipefail^M` fails in Git Bash) and Syncthing
  would then copy those files to the macOS machines — hence `-c
  core.autocrlf=false` in the clone command. Setup also checks: it stops before
  changing anything if any `.sh`/`.py`/`settings.base.json` contains CR (re-clone
  elsewhere with `core.autocrlf=false`; do not delete a folder that already
  syncs), stops if `core.autocrlf=true` and `.gitattributes` is missing, and
  otherwise sets `core.autocrlf=false` in the repo's `.git/config`.
- Encoding: `setup-machine.ps1` is saved as **UTF-8 with BOM** (Windows
  PowerShell 5.1 reads a BOM-less file as the ANSI code page and garbles the
  Korean text); keep the BOM when editing on macOS (`head -c3
  setup/setup-machine.ps1 | xxd` should show `efbbbf`). The other `.ps1` files
  and the `.vbs` are ASCII-only. Files the setup writes (GLOBAL.md, settings,
  hooks) are UTF-8 **without** BOM.
- First sync of a sub: a freshly cloned sub meets the main's working tree for
  the first time. If the main's tree differs from origin (uncommitted changes),
  Syncthing creates `*.sync-conflict-*` copies and the newer mtime (the new
  clone) can win. Commit and push on the main first (then `git pull` on the
  sub), or make the sub's tracked files identical to the main's working tree,
  before the first connection. Not automated.
- File permissions: Windows has no executable bit, so for files it has not
  synced before its Syncthing derives the mode from the file extension
  (extensions in `PATHEXT`, e.g. `.py` and `.vbs`, are sent as 755; everything
  else, `.sh` included, as 644). A freshly cloned sub has the newer mtime, so
  on the first sync a macOS main would take those modes: the `.sh` scripts lose
  their executable bit (the SessionStart hooks that run them fail) and git sees
  the tree as modified. Afterwards a `.py`/`.vbs` file rewritten on Windows
  (git alignment rewrites every file a commit touched) would gain the bit
  again. Setup therefore creates the Windows folder with Syncthing's **Ignore
  Permissions** on, and turns it on when re-run on an existing folder. It is
  set on the Windows side only; macOS machines keep exchanging modes with each
  other. Two things remain manual:
  - The cost of Ignore Permissions: editing the **content** of an executable
    script on Windows drops its executable bit on the macOS machines (the file
    is rewritten there with the default mode). Edit such scripts on macOS, or
    `chmod +x` them on macOS afterwards.
  - Right after a Windows sub is attached, run `git status --short` on the
    main. If `git diff --summary` lists `mode change` lines, `chmod` each file
    back to its old mode.
- Python scripts read/write UTF-8 explicitly (the Windows default code page
  would garble the Korean text in the settings).
- `git pull`: prefer pulling on a macOS machine. Files created on Windows may
  not carry the executable bit, and a pull from Windows could record scripts as
  non-executable; the other machines then receive them through Syncthing.
- Undo, in this order (PowerShell):
  1. Stop Syncthing: `Stop-ScheduledTask -TaskPath '\agent-sync\' -TaskName syncthing; Get-Process syncthing -ErrorAction SilentlyContinue | Stop-Process`
  2. Remove the jobs: `Get-ScheduledTask -TaskPath '\agent-sync\' | Unregister-ScheduledTask -Confirm:$false`
  3. Remove the firewall rule (Administrator): `Remove-NetFirewallRule -DisplayName 'agent-sync Syncthing'`
  4. Remove the links **without touching their targets**: for the junctions use
     `[System.IO.Directory]::Delete("$env:USERPROFILE\.claude\agents")`
     (non-recursive: removes only the junction; same for `skills`, `commands`;
     never `Remove-Item -Recurse` on a junction), for the file symlinks
     `Remove-Item "$env:USERPROFILE\.claude\CLAUDE.md"` (same for
     `.codex\AGENTS.md`, `.gemini\config\AGENTS.md`).
  5. Restore the backups: rename each `*.premerge.bak` back, and copy
     `settings.json.pre-agent-sync.bak` over `settings.json`.
  The Syncthing install (`%LOCALAPPDATA%\Programs\Syncthing`) and its config
  (`%LOCALAPPDATA%\Syncthing`) can then be deleted if you no longer need them.

## Folder layout

```
~/agent-sync/
├── memory/                    # auto-memory (Syncthing-only, not in git)
│   ├── _global/GLOBAL.md      #   global memory — loaded into every session
│   └── <repo-name>/           #   per-project memory — wired up by the hook
├── claude/
│   ├── CLAUDE.md              # global instructions (symlink target of ~/.claude/CLAUDE.md)
│   ├── agents|skills|commands/  # personal customizations (Syncthing-only, not in git)
│   ├── hooks/ensure-automemory.sh
│   └── settings.base.json     # shared settings (SessionStart hook, autoDreamEnabled, ...)
├── antigravity/AGENTS.md      # Antigravity global instructions
├── codex/AGENTS.md            # Codex global instructions
└── setup/                     # setup scripts (bash/launchd, PowerShell/Task Scheduler), agent handoff docs
```

## License

[MIT](LICENSE)
