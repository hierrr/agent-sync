#!/bin/bash
# SessionStart hook: ensure this git project's auto-memory points into ~/agent-sync.
# autoMemoryDirectory is only honored from settings.local.json / user settings
# (checked-in .claude/settings.json is ignored for this key), so each machine
# generates the local file deterministically from the repo folder name.
set -u

# Pick a python that really runs (on Windows "python3" may be the Store placeholder)
PYCMD=()
for cand in python3 python "py -3"; do
    if $cand -c 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
        read -r -a PYCMD <<< "$cand"
        break
    fi
done
if [ "${#PYCMD[@]}" -eq 0 ]; then
    echo "agent-sync: no working python3 found; skipping auto-memory setup" >&2
    exit 0
fi

# Link Antigravity too when it was installed after setup
"${PYCMD[@]}" "$HOME/agent-sync/setup/apply-antigravity-config.py" >/dev/null 2>&1 || true

root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
name=$(basename "$root")

mkdir -p "$root/.claude"
"${PYCMD[@]}" - "$root/.claude/settings.local.json" "$name" <<'PY'
import json, os, sys
path, name = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(path):
    try:
        with open(path, encoding="utf-8-sig") as f:
            data = json.load(f)
    except Exception:
        sys.exit(0)  # never clobber a malformed file
if "autoMemoryDirectory" in data:
    sys.exit(0)
data["autoMemoryDirectory"] = f"~/agent-sync/memory/{name}"
os.makedirs(os.path.expanduser(f"~/agent-sync/memory/{name}"), exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8", newline="\n") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.replace(tmp, path)
PY
# Migrate legacy per-project memory (pre-agent-sync ~/.claude/projects/<key>/memory)
# into the shared folder. Claude Code's key is the session cwd with every
# non-alphanumeric character (per code point, not byte — so locale must not
# matter; sed under LC_ALL=C mangles multibyte paths) turned into '-'.
# Copy file-by-file without
# overwriting and keep originals, so cluster machines sharing memory/ via
# Syncthing each contribute their own legacy files. Runs once per machine and
# source key — tracked by a local marker file — because nightly curation
# deletes/merges migrated files and a re-run of cp -n would resurrect them.
dst="$HOME/agent-sync/memory/$name"
# Git Bash paths are POSIX-style; Claude Code keys on the native Windows path
case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*) winpaths=1 ;;
    *) winpaths= ;;
esac
for p in "$PWD" "$root"; do
    if [ -n "$winpaths" ] && command -v cygpath >/dev/null 2>&1; then
        p=$(cygpath -w "$p" 2>/dev/null || printf '%s' "$p")
    fi
    key=$("${PYCMD[@]}" -c 'import re, sys; print(re.sub(r"[^A-Za-z0-9]", "-", sys.argv[1]))' "$p")
    src="$HOME/.claude/projects/$key/memory"
    [ -d "$src" ] || continue
    mark="$HOME/.claude/agent-sync-migrated/$key"
    [ -e "$mark" ] && continue
    mkdir -p "$dst"
    cp -Rn "$src/." "$dst/" 2>/dev/null || true
    mkdir -p "${mark%/*}"
    : > "$mark"
done
# Keep .claude out of accidental commits without touching the shared .gitignore
if ! git -C "$root" check-ignore -q .claude 2>/dev/null; then
    gitdir=$(git -C "$root" rev-parse --absolute-git-dir 2>/dev/null) || exit 0
    mkdir -p "$gitdir/info"
    grep -qxF ".claude/" "$gitdir/info/exclude" 2>/dev/null || echo ".claude/" >> "$gitdir/info/exclude"
fi
exit 0
