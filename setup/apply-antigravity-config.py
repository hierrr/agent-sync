#!/usr/bin/env python3
"""Antigravity 전역 지침 심링크와 ~/agent-sync/memory 쓰기 허용 규칙을 보장한다 (idempotent).
출력(한 줄씩): antigravity rules|permissions: linked / created / added / already ok / manual needed
"""
import json
import os
import shutil
import sys
import tempfile

# 표현 못 하는 문자로 출력이 죽지 않게
for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(errors="replace")
    except Exception:
        pass

HOME = os.path.expanduser("~")
SYNC = os.path.join(HOME, "agent-sync")
# Windows에서 섞이는 경로 구분자 정규화
RULE = "write_file(%s)" % os.path.normpath(os.path.expanduser("~/agent-sync/memory"))


def link_rules():
    target = os.path.join(HOME, ".gemini", "config", "AGENTS.md")
    source = os.path.join(SYNC, "antigravity", "AGENTS.md")
    if not os.path.isfile(source):
        print("antigravity rules: manual needed — 원본 없음: " + source)
    elif os.path.islink(target) and os.path.normcase(os.path.realpath(target)) == os.path.normcase(os.path.realpath(source)):
        print("antigravity rules: already ok")
    elif not os.path.lexists(target):
        os.makedirs(os.path.dirname(target), exist_ok=True)
        os.symlink(source, target)
        print("antigravity rules: linked")
    else:
        print("antigravity rules: manual needed — 기존 항목 있음: " + target)


def write_json(path, data, mode):
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".settings-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
            f.write("\n")
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def add_permission():
    path = os.path.join(HOME, ".gemini", "antigravity-cli", "settings.json")
    manual = "antigravity permissions: manual needed — 수동으로 추가 필요: %s (%s 의 permissions.allow 배열)" % (RULE, path)
    try:
        return _add(path, manual)
    except (OSError, ValueError):
        print(manual)


def _add(path, manual):
    if not os.path.exists(path):
        write_json(path, {"permissions": {"allow": [RULE]}}, 0o600)
        print("antigravity permissions: created")
        return
    with open(path, encoding="utf-8-sig") as f:  # BOM 허용
        data = json.load(f)
    perms = data.get("permissions", {}) if isinstance(data, dict) else None
    allow = perms.get("allow", []) if isinstance(perms, dict) else None
    if not isinstance(allow, list):
        print(manual)
        return
    if RULE in allow:
        print("antigravity permissions: already ok")
        return
    mode = os.stat(path).st_mode & 0o777
    backup = path + ".pre-agent-sync.bak"
    if not os.path.exists(backup):
        shutil.copy2(path, backup)
    allow.append(RULE)
    data.setdefault("permissions", perms)["allow"] = allow
    write_json(path, data, mode)
    print("antigravity permissions: added")


def main():
    if not os.path.isdir(os.path.join(HOME, ".gemini", "antigravity-cli")):
        return
    try:
        link_rules()
    except OSError as e:
        print("antigravity rules: manual needed — %s" % e)
    add_permission()


if __name__ == "__main__":
    main()
    sys.exit(0)
