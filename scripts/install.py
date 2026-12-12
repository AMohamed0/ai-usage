"""Manage the local app and CLI integrations without clobbering user config."""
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

CLAUDE_SETTINGS = HOME / ".claude/settings.json"
CLAUDE_PREFIX = "input=$(cat); "
CLAUDE_HOOK = (
    'if [ -x "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" ]; then '
    """printf '%s' "$input" | "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" """
    '--capture-claude >/dev/null 2>&1 || true; fi; '
)

CODEX_HOOKS = HOME / ".codex/hooks.json"
CODEX_COMMAND = (
    'if [ -x "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" ]; then '
    '"$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --notify-codex '
    ">/dev/null 2>&1 || true; fi; printf '{}\\n'"
)
CODEX_HOOK = {"type": "command", "command": CODEX_COMMAND}
CODEX_ENTRY = {"hooks": [CODEX_HOOK]}

AGY_SETTINGS = HOME / ".gemini/antigravity-cli/settings.json"
AGY_COMMAND = (
    'if [ -x "$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" ]; then '
    '"$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --capture-agy '
    ">/dev/null 2>&1 || true; fi"
)
AGY_STATUS_LINE = {
    "type": "command",
    "command": AGY_COMMAND,
    "stack_with_default": True,
}


def write_text_atomic(target, original_text, new_text, label):
    with tempfile.NamedTemporaryFile(mode="w", dir=target.parent, delete=False) as tmp:
        tmp.write(new_text)
    try:
        shutil.copymode(target, tmp.name)
        if target.read_text() != original_text:
            raise SystemExit(f"{label} changed during setup. Try again.")
        os.replace(tmp.name, target)
    finally:
        Path(tmp.name).unlink(missing_ok=True)


def create_json_atomic(path, config, label):
    new_text = json.dumps(config, indent=2, ensure_ascii=False) + "\n"
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as tmp:
        tmp.write(new_text)
    try:
        os.chmod(tmp.name, 0o600)
        if path.exists() or path.is_symlink():
            raise SystemExit(f"{label} changed during setup. Try again.")
        os.replace(tmp.name, path)
    finally:
        Path(tmp.name).unlink(missing_ok=True)


def update_claude_settings(install):
    if CLAUDE_SETTINGS.is_symlink() and not CLAUDE_SETTINGS.exists():
        print("Claude settings symlink target is missing. Left it unchanged.")
        return
    if not CLAUDE_SETTINGS.exists():
        print("Claude settings absent. Skipped status line integration.")
        return
    target = CLAUDE_SETTINGS.resolve(strict=True)
    text = target.read_text()
    try:
        config = json.loads(text)
    except json.JSONDecodeError:
        print("Invalid Claude settings JSON. Left it unchanged.")
        return
    if not isinstance(config, dict):
        print("Unexpected Claude settings format. Left it unchanged.")
        return
    line = config.get("statusLine", {})
    if not isinstance(line, dict):
        print("Unrecognized Claude status line. Left it unchanged.")
        return
    old = line.get("command", "")
    if not isinstance(old, str):
        print("Unrecognized Claude status line. Left it unchanged.")
        return
    if install:
        if CLAUDE_HOOK in old:
            return
        if line.get("type") != "command" or not old.startswith(CLAUDE_PREFIX):
            print("Unrecognized Claude status line. Left it unchanged.")
            return
        new = CLAUDE_PREFIX + CLAUDE_HOOK + old[len(CLAUDE_PREFIX):]
    else:
        if CLAUDE_HOOK not in old:
            return
        new = old.replace(CLAUDE_HOOK, "", 1)
    quoted = json.dumps(old, ensure_ascii=False)
    if text.count(quoted) != 1:
        raise SystemExit("Cannot safely identify the Claude status command.")
    result = text.replace(quoted, json.dumps(new, ensure_ascii=False), 1)
    line["command"] = new
    if json.loads(result) != config:
        raise SystemExit("Unexpected Claude settings change.")
    write_text_atomic(target, text, result, "Claude settings")
    print("Updated Claude status line.")


def is_codex_hook(item):
    return isinstance(item, dict) and item.get("command") == CODEX_COMMAND


def has_codex_hook(stop):
    return any(
        isinstance(entry, dict) and isinstance(entry.get("hooks"), list)
        and any(is_codex_hook(item) for item in entry["hooks"])
        for entry in stop
    )


def update_codex_hooks(install):
    if CODEX_HOOKS.is_symlink() and not CODEX_HOOKS.exists():
        print("Codex hooks symlink target is missing. Left it unchanged.")
        return
    if not CODEX_HOOKS.exists():
        if not install:
            return
        if not CODEX_HOOKS.parent.is_dir():
            print("Codex config directory absent. Skipped Stop hook integration.")
            return
        create_json_atomic(CODEX_HOOKS, {"hooks": {"Stop": [CODEX_ENTRY]}}, "Codex hooks")
        print("Updated Codex Stop hook.")
        return
    target = CODEX_HOOKS.resolve(strict=True)
    text = target.read_text()
    try:
        config = json.loads(text)
    except json.JSONDecodeError:
        print("Invalid Codex hooks JSON. Left it unchanged.")
        return
    if not isinstance(config, dict):
        print("Unexpected Codex hooks format. Left it unchanged.")
        return
    hooks = config.get("hooks")
    if install:
        if hooks is None:
            hooks = {}
            config["hooks"] = hooks
        if not isinstance(hooks, dict):
            print("Unexpected Codex hooks format. Left it unchanged.")
            return
        stop = hooks.get("Stop")
        if stop is None:
            stop = []
            hooks["Stop"] = stop
        if not isinstance(stop, list):
            print("Unexpected Codex Stop hooks format. Left it unchanged.")
            return
        if has_codex_hook(stop):
            return
        stop.append(CODEX_ENTRY)
    else:
        if not isinstance(hooks, dict):
            return
        stop = hooks.get("Stop")
        if not isinstance(stop, list):
            return
        new_stop = []
        changed = False
        for entry in stop:
            if isinstance(entry, dict) and isinstance(entry.get("hooks"), list):
                kept = [item for item in entry["hooks"] if not is_codex_hook(item)]
                if len(kept) != len(entry["hooks"]):
                    changed = True
                    if kept or any(key != "hooks" for key in entry):
                        updated = dict(entry)
                        updated["hooks"] = kept
                        new_stop.append(updated)
                    continue
            new_stop.append(entry)
        if not changed:
            return
        if new_stop:
            hooks["Stop"] = new_stop
        else:
            hooks.pop("Stop", None)
        if not hooks:
            config.pop("hooks", None)
    result = json.dumps(config, indent=2, ensure_ascii=False) + "\n"
    write_text_atomic(target, text, result, "Codex hooks")
    print("Updated Codex Stop hook.")


def update_agy_settings(install):
    if AGY_SETTINGS.is_symlink() and not AGY_SETTINGS.exists():
        print("Antigravity settings symlink target is missing. Left it unchanged.")
        return
    if not AGY_SETTINGS.exists():
        if not install:
            return
        if not AGY_SETTINGS.parent.is_dir():
            print("Antigravity config directory absent. Skipped status line integration.")
            return
        create_json_atomic(AGY_SETTINGS, {"statusLine": AGY_STATUS_LINE}, "Antigravity settings")
        print("Updated Antigravity status line.")
        return
    target = AGY_SETTINGS.resolve(strict=True)
    text = target.read_text()
    try:
        config = json.loads(text)
    except json.JSONDecodeError:
        print("Invalid Antigravity settings JSON. Left it unchanged.")
        return
    if not isinstance(config, dict):
        print("Unexpected Antigravity settings format. Left it unchanged.")
        return
    line = config.get("statusLine")
    ours = isinstance(line, dict) and line.get("command") == AGY_COMMAND
    if install:
        if ours:
            return
        if line is not None:
            print("Existing Antigravity status line left unchanged.")
            return
        config["statusLine"] = AGY_STATUS_LINE
    else:
        if not ours:
            return
        config.pop("statusLine", None)
    result = json.dumps(config, indent=2, ensure_ascii=False) + "\n"
    write_text_atomic(target, text, result, "Antigravity settings")
    print("Updated Antigravity status line.")


def update_integrations(install):
    update_claude_settings(install)
    update_codex_hooks(install)
    update_agy_settings(install)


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
        update_integrations(False)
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
    update_integrations(True)


if __name__ == "__main__":
    main()
