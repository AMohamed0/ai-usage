"""Verify repository security invariants: local-only Swift code, hardened workflows, clean fixtures."""
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile

FORBIDDEN_SWIFT = [
    (re.compile(r"^\s*import\s+(Network|CFNetwork|WebKit)\b"), "forbidden network framework import"),
    (
        re.compile(r"\b(URLSession|NSURLConnection|NWListener|NWConnection|NWBrowser|HTTPURLResponse|WKWebView|CFReadStreamCreateForHTTPRequest)\b"),
        "forbidden network or webview API in Sources/",
    ),
]

SECRET_PATTERNS = [
    (re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----"), "private key material"),
    (re.compile(r"\bgh[po]_[A-Za-z0-9]{36}\b"), "GitHub token"),
    (re.compile(r"\bgithub_pat_[A-Za-z0-9_]{22,}\b"), "GitHub fine-grained token"),
    (re.compile(r"\bsk-(?:ant|proj)-[A-Za-z0-9_-]{20,}\b"), "API secret key"),
    (re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b"), "Google API key"),
    (re.compile(r"\bAKIA[0-9A-Z]{16}\b"), "AWS access key"),
]

EMAIL_PATTERN = re.compile(r"\b[A-Za-z0-9._%+-]+@([A-Za-z0-9.-]+\.[A-Za-z]{2,})\b")
SAFE_EMAIL_DOMAINS = {"example.com", "example.org", "example.net"}
HOME_PATH_PATTERN = re.compile(r"(?:/Users/|/home/)[A-Za-z0-9._-]+/")

USES_PATTERN = re.compile(r"^\s*(?:-\s*)?uses:\s*['\"]?([^'\"\s#]+)['\"]?")
SHA_PIN_PATTERN = re.compile(r"@[0-9a-f]{40}$")
UNTRUSTED_EXPR = re.compile(
    r"\$\{\{\s*github\.(?:head_ref|event\.(?:pull_request\.(?:title|body|head\.(?:ref|label))|"
    r"issue\.(?:title|body)|comment\.body|review\.body))\s*\}\}"
)
PR_TARGET_PATTERN = re.compile(r"^\s*pull_request_target\s*:")


def check_sources(root: Path) -> list[str]:
    errors: list[str] = []
    sources = root / "Sources"
    if not sources.is_dir():
        return errors
    for path in sorted(sources.rglob("*.swift")):
        rel = path.relative_to(root)
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = line.split("//", 1)[0]
            for pattern, reason in FORBIDDEN_SWIFT:
                if pattern.search(code):
                    errors.append(f"{rel}:{lineno}: {reason}")
    return errors


def check_workflows(root: Path) -> list[str]:
    errors: list[str] = []
    workflows = root / ".github/workflows"
    if not workflows.is_dir():
        return errors
    for path in sorted(workflows.glob("*.y*ml")):
        rel = path.relative_to(root)
        lines = path.read_text(encoding="utf-8").splitlines()
        if not any(re.match(r"^permissions\s*:", line) for line in lines):
            errors.append(f"{rel}: missing top-level permissions block")
        in_run = False
        run_indent = 0
        for lineno, line in enumerate(lines, 1):
            stripped = line.lstrip()
            indent = len(line) - len(stripped)
            if in_run and stripped and indent <= run_indent:
                in_run = False
            if stripped.startswith("#"):
                continue
            if PR_TARGET_PATTERN.match(line):
                errors.append(f"{rel}:{lineno}: pull_request_target is forbidden")
            match = USES_PATTERN.match(line)
            if match:
                ref = match.group(1)
                if not ref.startswith("./") and not SHA_PIN_PATTERN.search(ref):
                    errors.append(f"{rel}:{lineno}: action '{ref}' must be pinned to a full 40-char commit SHA")
            if re.match(r"^\s*(?:-\s*)?run\s*:", line):
                if UNTRUSTED_EXPR.search(line):
                    errors.append(f"{rel}:{lineno}: untrusted github expression interpolated in run:")
                if line.rstrip().endswith(("|", ">", "|-", ">-")):
                    in_run = True
                    run_indent = indent
            elif in_run and UNTRUSTED_EXPR.search(line):
                errors.append(f"{rel}:{lineno}: untrusted github expression interpolated in run: block")
    return errors


def check_secrets_and_fixtures(root: Path, tracked_files: list[Path]) -> list[str]:
    errors: list[str] = []
    for path in tracked_files:
        rel = path.relative_to(root)
        if rel == Path("Tests/security.py") or not path.is_file():
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            for pattern, reason in SECRET_PATTERNS:
                if pattern.search(line):
                    errors.append(f"{rel}:{lineno}: possible {reason}")
            if rel.parts[:2] == ("Tests", "Fixtures"):
                for match in EMAIL_PATTERN.finditer(line):
                    if match.group(1).lower() not in SAFE_EMAIL_DOMAINS:
                        errors.append(f"{rel}:{lineno}: non-example email in fixture")
                if HOME_PATH_PATTERN.search(line):
                    errors.append(f"{rel}:{lineno}: personal home directory path in fixture")
    return errors


def check_static_assets(root: Path) -> list[str]:
    errors: list[str] = []
    for folder in ("docs", "Resources"):
        base = root / folder
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            rel = path.relative_to(root)
            if path.is_symlink():
                errors.append(f"{rel}: symlink not allowed in {folder}/")
            elif path.is_file() and (path.stat().st_mode & (stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)):
                errors.append(f"{rel}: executable bit not allowed in {folder}/")
    return errors


def git_tracked_files(root: Path) -> list[Path]:
    out = subprocess.check_output(["git", "-C", str(root), "ls-files", "-z"], text=False)
    return [root / p.decode("utf-8") for p in out.split(b"\0") if p]


def audit(root: Path, tracked_files: list[Path] | None = None) -> list[str]:
    files = tracked_files if tracked_files is not None else git_tracked_files(root)
    return (
        check_sources(root)
        + check_workflows(root)
        + check_secrets_and_fixtures(root, files)
        + check_static_assets(root)
    )


def self_test() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "Sources/Clearance").mkdir(parents=True)
        (root / ".github/workflows").mkdir(parents=True)
        (root / "Tests/Fixtures").mkdir(parents=True)
        (root / "docs").mkdir(parents=True)

        bad_swift = root / "Sources/Clearance/Bad.swift"
        bad_swift.write_text("import Network\nlet _ = URLSession.shared\n", encoding="utf-8")
        assert len(check_sources(root)) == 2

        bad_wf = root / ".github/workflows/bad.yml"
        bad_wf.write_text(
            "on:\n  pull_request_target:\njobs:\n  x:\n    steps:\n"
            "      - uses: actions/checkout@v4\n"
            "      - run: |\n          echo ${{ github.event.pull_request.title }}\n",
            encoding="utf-8",
        )
        wf_errs = check_workflows(root)
        assert any("permissions" in e for e in wf_errs)
        assert any("pull_request_target" in e for e in wf_errs)
        assert any("40-char" in e for e in wf_errs)
        assert any("untrusted github expression" in e for e in wf_errs)

        bad_fix = root / "Tests/Fixtures/leak.json"
        bad_fix.write_text('{"email": "real@company.io", "path": "/Users/alice/x", "k": "ghp_' + 'a' * 36 + '"}\n', encoding="utf-8")
        fix_errs = check_secrets_and_fixtures(root, [bad_fix])
        assert len(fix_errs) == 3

        bad_doc = root / "docs/exec.txt"
        bad_doc.write_text("hi\n", encoding="utf-8")
        bad_doc.chmod(0o755)
        assert len(check_static_assets(root)) == 1


def main() -> None:
    if "--self-test" in sys.argv[1:]:
        self_test()
    errors = audit(Path.cwd())
    if errors:
        for error in errors:
            print(f"security check failed: {error}", file=sys.stderr)
        raise SystemExit(1)
    print("Passed security checks")


if __name__ == "__main__":
    main()
