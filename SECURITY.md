# Security

## Reporting a vulnerability

Report it privately through **Security > Report a vulnerability** on this
repository. Do not open a public issue for it. Include the Clearance version,
your macOS version and the steps to reproduce.

Only the latest release receives fixes.

## Verifying a release

Every GitHub release includes a SHA-256 checksum and a GitHub build provenance
attestation signed in the isolated `publish` workflow job:

```sh
shasum -a 256 -c Clearance-1.0.0.zip.sha256
gh attestation verify Clearance-1.0.0.zip --owner AMohamed0
```

## What is in scope

- Clearance's changes to Claude Code, Codex and Antigravity settings.
- The entry points those CLIs call (`--capture-claude`, `--capture-agy` and
  `--notify-codex`), relocation/signing checks and the cached readings they write.
- The pull request, security gate (`Tests/security.py`) and release workflows.

Clearance reads allowances through the provider CLIs, makes no network calls of
its own and holds no credentials. Problems in a CLI belong with its vendor.
