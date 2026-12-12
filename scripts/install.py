"""Manage the local app and preserve the existing Claude status command."""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

HOME = Path.home()
APP = HOME / "Applications/AI Usage.app"
BUILD = Path("dist/AI Usage.zip")
SETTINGS = HOME / ".claude/settings.json"
PREFIX = "input=$(cat); "
HOOK = (
    'if [ -x "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" ]; then '
    """printf '%s' "$input" | "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" """
    '--capture-claude >/dev/null 2>&1 || true; fi; '
)


def update_settings(install):
    if not SETTINGS.exists():
        print("Claude settings absent. Skipped status line integration.")
        return
    target = SETTINGS.resolve(strict=True)
    text = target.read_text()
    config = json.loads(text)
    line = config.get("statusLine", {})
    old = line.get("command", "")
    if install:
        if HOOK in old:
            return
        if line.get("type") != "command" or not old.startswith(PREFIX):
            print("Unrecognized Claude status line. Left it unchanged.")
            return
        new = PREFIX + HOOK + old[len(PREFIX):]
    else:
        if HOOK not in old:
            return
        new = old.replace(HOOK, "", 1)
    quoted = json.dumps(old, ensure_ascii=False)
    if text.count(quoted) != 1:
        raise SystemExit("Cannot safely identify the Claude status command.")
    result = text.replace(quoted, json.dumps(new, ensure_ascii=False), 1)
    line["command"] = new
    if json.loads(result) != config:
        raise SystemExit("Unexpected Claude settings change.")
    with tempfile.NamedTemporaryFile(mode="w", dir=target.parent, delete=False) as tmp:
        tmp.write(result)
    try:
        shutil.copymode(target, tmp.name)
        if target.read_text() != text:
            raise SystemExit("Claude settings changed during setup. Try again.")
        os.replace(tmp.name, target)
    finally:
        Path(tmp.name).unlink(missing_ok=True)
    print("Updated Claude status line.")


def main():
    if sys.argv[1:] not in (["install"], ["uninstall"]):
        raise SystemExit("Use install or uninstall.")
    if APP.is_symlink():
        raise SystemExit("Unexpected application symlink.")
    if APP.exists():
        with (APP / "Contents/Info.plist").open("rb") as stream:
            if plistlib.load(stream).get("CFBundleIdentifier") != "local.ai-usage.menubar":
                raise SystemExit("A different app already occupies the destination.")
    if sys.argv[1] == "uninstall":
        update_settings(False)
        if APP.exists():
            shutil.rmtree(APP)
        return
    APP.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=APP.parent) as stage:
        copy = Path(stage) / APP.name
        subprocess.run(["/usr/bin/ditto", "-x", "-k", str(BUILD), stage], check=True)
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(copy)], check=True)
        backup = Path(stage) / "previous.app"
        if APP.exists():
            APP.rename(backup)
        try:
            copy.rename(APP)
        except OSError:
            if backup.exists():
                backup.rename(APP)
            raise
    update_settings(True)


if __name__ == "__main__":
    main()
