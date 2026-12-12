"""Install or remove the local app. The app connects the CLIs itself."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

HOME = Path.home()
APP = HOME / "Applications/AI Usage.app"
BUILD = Path("dist/AI Usage.zip")



def integrate(action):
    """Let the app add or remove its own commands in the CLI settings."""
    for binary in (APP / "Contents/MacOS/AIUsage", Path(".build/release/AIUsage")):
        if binary.exists():
            subprocess.run([str(binary), "--" + action], check=True)
            return
    print("Build the app to remove its commands from the CLI settings: make build")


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
        integrate("disconnect")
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
    integrate("connect")


if __name__ == "__main__":
    main()
