#!/bin/bash
# Nightly maintenance driver (main and solo roles; launchd on macOS, Task
# Scheduler on Windows). Aligns this
# machine's git bookkeeping to origin/main first, so the merge/dream passes
# below always run against current scripts rather than stale git state.
set -euo pipefail

# launchd supplies only the bare system PATH; make sure claude (and anything
# it spawns) resolves the same way it would in a user shell.
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

before=$(git -C "$DIR" rev-parse -q --verify HEAD 2>/dev/null || true)
"$DIR/setup/git-align.sh"
# main and solo get no content via Syncthing: fast-forward unless there is local work
if [ -n "$before" ] &&
        git -C "$DIR" merge-base --is-ancestor HEAD origin/main 2>/dev/null &&
        git -C "$DIR" diff --quiet HEAD 2>/dev/null &&
        git -C "$DIR" diff --cached --quiet 2>/dev/null; then
    git -C "$DIR" merge -q --ff-only origin/main >/dev/null 2>&1 || true
fi
after=$(git -C "$DIR" rev-parse -q --verify HEAD 2>/dev/null || true)
# git-align's reset runs no post-merge hook: signal the subs
if [ -n "$before" ] && [ "$before" != "$after" ]; then
    date +%s > "$DIR/.last-pull"
fi

# Pick a python that really runs (on Windows "python3" may be the Store placeholder)
PYCMD=()
for cand in python3 python "py -3"; do
    if $cand -c 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
        read -r -a PYCMD <<< "$cand"
        break
    fi
done
if [ "${#PYCMD[@]}" -eq 0 ]; then
    echo "nightly: no working python3 found" >&2
    exit 1
fi

"${PYCMD[@]}" "$DIR/setup/merge-sync-conflicts.py"
