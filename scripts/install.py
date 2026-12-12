"""Install or remove the local app. The app places itself and connects the CLIs."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

APP = Path.home() / "Applications/Clearance.app"
BUILD = Path("dist/Clearance.zip")
BINARY = "Contents/MacOS/Clearance"


def verify_installed_app():
    contents = APP / "Contents"
    paths = [APP, contents, contents / "Info.plist", contents / "MacOS", APP / BINARY]
    if any(path.is_symlink() for path in paths):
        raise SystemExit("Refusing to uninstall through an application symlink.")
    with (contents / "Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    if (info.get("CFBundleIdentifier"), info.get("CFBundleExecutable")) != ("local.clearance.menubar", "Clearance"):
        raise SystemExit("A different app occupies the destination.")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(APP)], check=True)


def main():
    if sys.argv[1:] == ["install"]:
        with tempfile.TemporaryDirectory() as stage:
            subprocess.run(["/usr/bin/ditto", "-x", "-k", str(BUILD), stage], check=True)
            built = Path(stage) / APP.name
            subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(built)], check=True)
            subprocess.run([str(built / BINARY), "--relocate"], check=True)
        subprocess.run([str(APP / BINARY), "--connect"], check=True)
    elif sys.argv[1:] == ["uninstall"]:
        if APP.is_symlink() or APP.exists():
            verify_installed_app()
            subprocess.run([str(APP / BINARY), "--disconnect"], check=True)
            shutil.rmtree(APP)
        elif Path(".build/release/Clearance").exists():
            subprocess.run([".build/release/Clearance", "--disconnect"], check=True)
        else:
            print("Build the app to remove its commands from the CLI settings: make build")
    else:
        raise SystemExit("Use install or uninstall.")


if __name__ == "__main__":
    main()
