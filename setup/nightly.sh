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

"$DIR/setup/git-align.sh"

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
