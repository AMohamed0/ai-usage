"""Check release version rules without touching Git history."""
import importlib.util
import subprocess
import sys

spec = importlib.util.spec_from_file_location("release_version", "scripts/version.py")
version = importlib.util.module_from_spec(spec)
spec.loader.exec_module(version)

assert version.next_version("1.4.2", ["fix: round tax", "docs: explain"]) == "1.4.3"
assert version.next_version("1.4.2", ["perf(cache): skip a reload"]) == "1.4.3"
assert version.next_version("1.4.2", ["fix: a", "feat(menu): add a row\n\n* fix: nested bullet"]) == "1.5.0"
assert version.next_version("1.4.2", ["feat!: drop macOS 13"]) == "2.0.0"
assert version.next_version("1.4.2", ["fix: a\n\nBREAKING CHANGE: cache format"]) == "2.0.0"
assert version.next_version("1.4.2", ["docs: a", "ci: b", "chore: c", "refactor: d", "Merge branch"]) is None
assert version.next_version("1.4.2", []) is None


def title(text):
    return subprocess.run([sys.executable, "scripts/version.py", "check-title", text],
                          capture_output=True).returncode == 0


assert title("feat: update readings live")
assert title("fix(installer)!: remove the old hook")
assert not title("Update readings")
assert not title("feat:missing space")
assert not title("feature: unknown type")
print("Passed version and title checks")
