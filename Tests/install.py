"""Exercise installation in a temporary home, including real capture and hook commands."""
import json
import os
import plistlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


def setup(action, env):
    subprocess.run([sys.executable, "scripts/install.py", action], env=env, check=True)


# 1. Symlinked Claude, Codex and Antigravity configs with idempotency, capture and clean uninstall.
with tempfile.TemporaryDirectory() as temp:
    home = Path(temp)
    claude_target = home / "dotfiles-claude.json"
    claude_settings = home / ".claude/settings.json"
    claude_settings.parent.mkdir()
    claude_settings.symlink_to(claude_target)
    claude_original = json.dumps({
        "statusLine": {"type": "command", "command": 'input=$(cat); printf "%s" "$input"'},
        "other": "untouched",
    }, indent=2)
    claude_target.write_text(claude_original)

    codex_target = home / "dotfiles-codex-hooks.json"
    codex_hooks = home / ".codex/hooks.json"
    codex_hooks.parent.mkdir()
    codex_hooks.symlink_to(codex_target)
    codex_original = {
        "hooks": {
            "Stop": [{"hooks": [{"type": "command", "command": "echo existing-stop"}]}],
            "PreToolUse": [{"hooks": [{"type": "command", "command": "echo existing-pre"}]}],
        },
        "other": True,
    }
    codex_target.write_text(json.dumps(codex_original, indent=2) + "\n")

    agy_target = home / "dotfiles-agy.json"
    agy_settings = home / ".gemini/antigravity-cli/settings.json"
    agy_settings.parent.mkdir(parents=True)
    agy_settings.symlink_to(agy_target)
    agy_original = {"theme": "dark"}
    agy_target.write_text(json.dumps(agy_original, indent=2) + "\n")

    cache = home / "cache"
    env = dict(os.environ, HOME=temp, CLEARANCE_CACHE=str(cache), CLEARANCE_NO_NOTIFY="1")

    setup("install", env)
    setup("install", env)

    # Verify Claude statusLine capture preserves stdout and writes minimal normalized cache.
    claude_cmd = json.loads(claude_settings.read_text())["statusLine"]["command"]
    assert claude_cmd.count("--capture-claude") == 1
    claude_payload = Path("Tests/Fixtures/claude.json").read_bytes().strip()
    claude_out = subprocess.check_output(["/bin/sh", "-c", claude_cmd], input=claude_payload, env=env)
    assert claude_out == claude_payload
    claude_saved = json.loads((cache / "claude.json").read_text())
    assert claude_saved["rows"][0]["percent"] == 84.7
    assert "context_window" not in str(claude_saved)

    # Verify Codex Stop hook preserves existing entries, emits {}, never stores stdin.
    codex_config = json.loads(codex_hooks.read_text())
    assert codex_config["other"] is True
    assert codex_config["hooks"]["PreToolUse"] == codex_original["hooks"]["PreToolUse"]
    stop_entries = codex_config["hooks"]["Stop"]
    assert len(stop_entries) == 2
    assert stop_entries[0] == codex_original["hooks"]["Stop"][0]
    codex_cmd = stop_entries[1]["hooks"][0]["command"]
    assert "--notify-codex" in codex_cmd
    codex_out = subprocess.check_output(
        ["/bin/sh", "-c", codex_cmd],
        input=b'{"secret_transcript":"must-not-be-stored"}',
        env=env,
    )
    assert json.loads(codex_out.decode()) == {}
    assert not (cache / "codex.json").exists()

    # Verify Antigravity statusLine preserves built-in display and captures minimal normalized quota.
    agy_config = json.loads(agy_settings.read_text())
    assert agy_config["theme"] == "dark"
    agy_line = agy_config["statusLine"]
    assert agy_line["type"] == "command"
    assert agy_line["stack_with_default"] is True
    assert "--capture-agy" in agy_line["command"]
    agy_payload = Path("Tests/Fixtures/agy-statusline.json").read_bytes()
    agy_out = subprocess.check_output(["/bin/sh", "-c", agy_line["command"]], input=agy_payload, env=env)
    assert agy_out == b""
    agy_saved = json.loads((cache / "antigravity.json").read_text())
    assert [row["group"] for row in agy_saved["rows"]] == [
        "Gemini Models", "Gemini Models",
        "Claude & GPT via Google", "Claude & GPT via Google",
    ]
    assert [row["label"] for row in agy_saved["rows"]] == ["5 hours", "Weekly", "5 hours", "Weekly"]
    assert "session" not in str(agy_saved)
    first_timestamp = agy_saved["at"]

    # A partial agy statusLine update keeps the other windows with their original timestamp.
    time.sleep(0.02)
    partial_payload = json.dumps({"quota": {"gemini-5h": {"remaining_fraction": 0.6}}}).encode()
    agy_out_partial = subprocess.check_output(["/bin/sh", "-c", agy_line["command"]], input=partial_payload, env=env)
    assert agy_out_partial == b""
    agy_merged = json.loads((cache / "antigravity.json").read_text())
    assert agy_merged["at"] > first_timestamp
    assert [row["label"] for row in agy_merged["rows"]] == ["5 hours", "Weekly", "5 hours", "Weekly"]
    assert agy_merged["rows"][0]["percent"] == 60
    assert "updatedAt" not in agy_merged["rows"][0]
    assert [row["updatedAt"] for row in agy_merged["rows"][1:]] == [first_timestamp] * 3

    # Explicit removals must work even if no active window accompanies them.
    disabled = {key: {"disabled": True} for key in json.loads(agy_payload)["quota"]}
    subprocess.run(["/bin/sh", "-c", agy_line["command"]], env=env, check=True,
                   input=json.dumps({"quota": disabled}).encode())
    assert json.loads((cache / "antigravity.json").read_text())["rows"] == []

    # Fields the CLIs add to our entries do not stop a reinstall or the uninstall from matching them.
    codex_config["hooks"]["Stop"][1]["hooks"][0]["timeout"] = 30
    codex_target.write_text(json.dumps(codex_config, indent=2) + "\n")
    agy_config["statusLine"]["padding"] = 0
    agy_target.write_text(json.dumps(agy_config, indent=2) + "\n")
    setup("install", env)
    assert json.loads(codex_target.read_text()) == codex_config
    assert json.loads(agy_target.read_text()) == agy_config

    # Uninstall restores all configs and preserves symlinks.
    setup("uninstall", env)
    assert claude_settings.is_symlink() and claude_target.read_text() == claude_original
    assert codex_hooks.is_symlink() and json.loads(codex_target.read_text()) == codex_original
    assert agy_settings.is_symlink() and json.loads(agy_target.read_text()) == agy_original
    assert not (home / "Applications/Clearance.app").exists()

    # After uninstall, Codex hook command still succeeds cleanly with {}.
    post_uninstall_out = subprocess.check_output(["/bin/sh", "-c", codex_cmd], input=b"{}", env=env)
    assert json.loads(post_uninstall_out.decode()) == {}

# 2. Guard conflicting customizations, absent files, and malformed structures without clobbering.
with tempfile.TemporaryDirectory() as temp:
    home = Path(temp)
    (home / ".codex").mkdir()
    agy_dir = home / ".gemini/antigravity-cli"
    agy_dir.mkdir(parents=True)
    custom_agy = json.dumps({
        "statusLine": {"type": "command", "command": "echo custom-status", "stack_with_default": False},
    }, indent=2) + "\n"
    agy_file = agy_dir / "settings.json"
    agy_file.write_text(custom_agy)
    env = dict(os.environ, HOME=temp, CLEARANCE_NO_NOTIFY="1")

    setup("install", env)
    # Custom agy statusLine is untouched; new codex hooks.json was created cleanly.
    assert agy_file.read_text() == custom_agy
    codex_file = home / ".codex/hooks.json"
    assert codex_file.exists()
    assert len(json.loads(codex_file.read_text())["hooks"]["Stop"]) == 1

    setup("uninstall", env)
    assert agy_file.read_text() == custom_agy
    assert json.loads(codex_file.read_text()) == {}

    # Malformed Codex hooks structure is skipped without clobbering.
    bad_codex = '{"hooks": {"Stop": "not-a-list"}}\n'
    codex_file.write_text(bad_codex)
    setup("install", env)
    assert codex_file.read_text() == bad_codex
    setup("uninstall", env)
    assert codex_file.read_text() == bad_codex

# 3. Another app or a link under the same name is never replaced.
with tempfile.TemporaryDirectory() as temp:
    home = Path(temp)
    other = home / "Applications/Clearance.app"
    (other / "Contents").mkdir(parents=True)
    (other / "Contents/Info.plist").write_text(
        '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>'
        "<key>CFBundleIdentifier</key><string>example.other</string></dict></plist>"
    )
    env = dict(os.environ, HOME=temp, CLEARANCE_NO_NOTIFY="1")
    failed = subprocess.run([sys.executable, "scripts/install.py", "install"], env=env, capture_output=True)
    assert failed.returncode != 0
    assert sorted(path.name for path in other.parent.iterdir()) == ["Clearance.app"]
    assert not (other / "Contents/MacOS").exists()

    shutil.rmtree(other)
    target = home / "elsewhere.app"
    target.mkdir()
    other.symlink_to(target)
    failed = subprocess.run([sys.executable, "scripts/install.py", "install"], env=env, capture_output=True)
    assert failed.returncode != 0
    assert other.is_symlink() and not any(target.iterdir())

    # Uninstall must apply the same checks as install, before executing any code.
    (target / "Contents/MacOS").mkdir(parents=True)
    binary = target / "Contents/MacOS/Clearance"
    binary.write_text('#!/bin/sh\ntouch "$HOME/ran"\n')
    binary.chmod(0o755)
    for linked in (True, False):
        if not linked:
            other.unlink()
            target.rename(other)
        (other / "Contents/Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "local.clearance.menubar" if linked else "test.other"
        }))
        failed = subprocess.run([sys.executable, "scripts/install.py", "uninstall"], env=env, capture_output=True)
        assert failed.returncode and other.exists() and not (home / "ran").exists()

# Older builds must not silently replace a newer copy.
with tempfile.TemporaryDirectory() as temp:
    env = dict(os.environ, HOME=temp, CLEARANCE_NO_NOTIFY="1")
    setup("install", env)
    plist = Path(temp) / "Applications/Clearance.app/Contents/Info.plist"
    info = plistlib.loads(plist.read_bytes())
    info["CFBundleShortVersionString"] = "9999.0.0"
    plist.write_bytes(plistlib.dumps(info))
    failed = subprocess.run([sys.executable, "scripts/install.py", "install"], env=env, capture_output=True)
    assert failed.returncode and plistlib.loads(plist.read_bytes()) == info

# 4. Claude Code with no status line, and with one that does not keep its input in a variable.
with tempfile.TemporaryDirectory() as temp:
    home = Path(temp)
    settings = home / ".claude/settings.json"
    settings.parent.mkdir()
    cache = home / "cache"
    env = dict(os.environ, HOME=temp, CLEARANCE_CACHE=str(cache), CLEARANCE_NO_NOTIFY="1")
    payload = Path("Tests/Fixtures/claude.json").read_bytes().strip()

    def run(command, home_for_run=temp):
        return subprocess.run(["/bin/sh", "-c", command], input=payload, capture_output=True,
                              env=dict(env, HOME=home_for_run))

    # Without a status line the app adds one that captures and prints nothing.
    setup("install", env)
    added = json.loads(settings.read_text())["statusLine"]
    assert added["type"] == "command"
    result = run(added["command"])
    assert (result.returncode, result.stdout) == (0, b"")
    assert json.loads((cache / "claude.json").read_text())["rows"][0]["percent"] == 84.7
    setup("uninstall", env)
    assert json.loads(settings.read_text()) == {}

    # An existing script keeps its input, its output and its exit status.
    script = home / "status line.sh"
    script.write_text('#!/bin/sh\ninput=$(cat)\nprintf "%s:" "$1"\nprintf "%s" "$input" | wc -c | tr -d " "\nexit 3\n')
    script.chmod(0o755)
    original = json.dumps({"statusLine": {"type": "command", "command": f'"{script}" label # note'}}, indent=2)
    settings.write_text(original)
    plain = run(json.loads(original)["statusLine"]["command"])
    assert (plain.returncode, plain.stdout) == (3, f"label:{len(payload)}\n".encode())

    shutil.rmtree(cache)
    setup("install", env)
    setup("install", env)
    wrapped = json.loads(settings.read_text())["statusLine"]["command"]
    assert wrapped.count("--capture-claude") == 1
    result = run(wrapped)
    assert (result.returncode, result.stdout) == (plain.returncode, plain.stdout)
    assert json.loads((cache / "claude.json").read_text())["rows"][0]["percent"] == 84.7

    # With the app gone and the settings not yet restored, the status line still works.
    with tempfile.TemporaryDirectory() as elsewhere:
        result = run(wrapped, elsewhere)
        assert (result.returncode, result.stdout) == (plain.returncode, plain.stdout)

    setup("uninstall", env)
    assert settings.read_text() == original

    # A line reader sees the same bytes, including all final newlines.
    command = 'while IFS= read -r line; do printf "%s\\n" "$line"; done'
    original = json.dumps({"statusLine": {"type": "command", "command": command}})
    settings.write_text(original)
    setup("install", env)
    wrapped = json.loads(settings.read_text())["statusLine"]["command"]
    def output(cmd, data):
        return subprocess.check_output(["/bin/sh", "-c", cmd], input=data, env=env)

    for suffix in (b"", b"\n", b"\n\n"):
        assert output(command, payload + suffix) == output(wrapped, payload + suffix)
    setup("uninstall", env)
    assert settings.read_text() == original

print("Passed installation, capture, hook and uninstall checks")
