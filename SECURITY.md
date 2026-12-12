# Security

## Reporting a vulnerability

Report it privately through **Security > Report a vulnerability** on this
repository. Do not open a public issue for it. Include the app version, your
macOS version and the steps to reproduce.

Only the latest release receives fixes.

## What is in scope

- The installer's changes to Claude Code, Codex and Antigravity settings.
- The entry points those CLIs call (`--capture-claude`, `--capture-agy` and
  `--notify-codex`) and the cached readings they write.
- The pull request and release workflows.

The app reads allowances through the provider CLIs and holds no credentials of
its own. Problems in a CLI belong with its vendor.
