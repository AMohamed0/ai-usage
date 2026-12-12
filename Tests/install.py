"""Exercise installation in a temporary home, including the real capture binary."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as temp:
    home = Path(temp)
    target = home / "dotfiles.json"
    settings = home / ".claude/settings.json"
    settings.parent.mkdir()
    settings.symlink_to(target)
    original = json.dumps({
        "statusLine": {"type": "command", "command": 'input=$(cat); printf "%s" "$input"'},
        "other": "untouched",
    }, indent=2)
    target.write_text(original)
    cache = home / "cache"
    env = dict(os.environ, HOME=temp, AI_USAGE_CACHE=str(cache))

    def setup(action):
        subprocess.run([sys.executable, "scripts/install.py", action], env=env, check=True)

    setup("install")
    setup("install")
    command = json.loads(settings.read_text())["statusLine"]["command"]
    payload = Path("Tests/Fixtures/claude.json").read_bytes().strip()
    output = subprocess.check_output(["/bin/sh", "-c", command], input=payload, env=env)
    assert output == payload
    saved = json.loads((cache / "claude.json").read_text())
    assert saved["rows"][0]["percent"] == 84.7
    assert "context_window" not in str(saved)
    assert command.count("--capture-claude") == 1
    setup("uninstall")
    assert settings.is_symlink() and target.read_text() == original
    assert not (home / "Applications/AI Usage.app").exists()
    print("Passed installation, capture and uninstall checks")
