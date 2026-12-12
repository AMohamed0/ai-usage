"""Check Conventional Commit titles and derive the next release version from them."""
import plistlib
import re
import subprocess
import sys

SUBJECT = re.compile(r"^(feat|fix|perf|refactor|docs|test|build|ci|chore|revert)(\([a-z0-9._-]+\))?(!)?: \S")
BREAKING = re.compile(r"^BREAKING[ -]CHANGE: ", re.MULTILINE)
MAJOR, MINOR, PATCH = 0, 1, 2
BUMPS = {"feat": MINOR, "fix": PATCH, "perf": PATCH}


def bump(messages):
    """Return the largest bump the commit messages call for, or None when nothing ships."""
    level = None
    for message in messages:
        match = SUBJECT.match(message)
        if not match:
            continue
        found = MAJOR if match.group(3) or BREAKING.search(message) else BUMPS.get(match.group(1))
        if found is not None and (level is None or found < level):
            level = found
    return level


def next_version(last, messages):
    """Return the version after `last` ("1.4.2"), or None when the messages ship nothing."""
    level = bump(messages)
    if level is None:
        return None
    parts = [int(part) for part in last.split(".")]
    parts[level] += 1
    parts[level + 1:] = [0] * (PATCH - level)
    return ".".join(map(str, parts))


def git(*arguments):
    return subprocess.run(["git", *arguments], capture_output=True, text=True, check=True).stdout


def main():
    if sys.argv[1:2] == ["check-title"] and len(sys.argv) == 3:
        if not SUBJECT.match(sys.argv[2]):
            raise SystemExit("Use a Conventional Commit title, such as 'fix: handle a missing reset time'.")
        return
    if sys.argv[1:] != ["next"]:
        raise SystemExit("Use check-title TITLE or next.")
    tags = git("tag", "--merged", "HEAD", "--list", "v[0-9]*.[0-9]*.[0-9]*", "--sort=-v:refname").split()
    if not tags:
        # The first release takes the version the bundle already declares.
        with open("Resources/Info.plist", "rb") as stream:
            print(plistlib.load(stream)["CFBundleShortVersionString"])
        return
    messages = git("log", "--format=%B%x00", f"{tags[0]}..HEAD").split("\0")
    version = next_version(tags[0][1:], [message.strip() for message in messages])
    if version:
        print(version)


if __name__ == "__main__":
    main()
