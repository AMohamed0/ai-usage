"""Install or remove the local app. The app places itself and connects the CLIs."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

APP = Path.home() / "Applications/AI Usage.app"
BUILD = Path("dist/AI Usage.zip")
BINARY = "Contents/MacOS/AIUsage"


def main():
    if sys.argv[1:] == ["install"]:
        with tempfile.TemporaryDirectory() as stage:
            subprocess.run(["/usr/bin/ditto", "-x", "-k", str(BUILD), stage], check=True)
            built = Path(stage) / APP.name
            subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(built)], check=True)
            subprocess.run([str(built / BINARY), "--relocate"], check=True, stdout=subprocess.DEVNULL)
        subprocess.run([str(APP / BINARY), "--connect"], check=True)
    elif sys.argv[1:] == ["uninstall"]:
        if (APP / BINARY).exists():
            subprocess.run([str(APP / BINARY), "--disconnect"], check=True)
            shutil.rmtree(APP)
        elif Path(".build/release/AIUsage").exists():
            subprocess.run([".build/release/AIUsage", "--disconnect"], check=True)
        else:
            print("Build the app to remove its commands from the CLI settings: make build")
    else:
        raise SystemExit("Use install or uninstall.")


if __name__ == "__main__":
    main()
